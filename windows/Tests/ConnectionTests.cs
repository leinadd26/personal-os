using System.Text.Json;
using PersonalOS.Companion.Core.Cloud;

namespace PersonalOS.Companion.Tests;

/// <summary>Signing in, sharing and being controlled, against a server with the rules of the database.</summary>
public sealed class ConnectionTests : IAsyncLifetime
{
    private readonly TemporaryFolder folder = new();
    private readonly FakeDesktop desktop = FakeDesktop.WithTwoMonitors();
    private readonly FakeCloud cloud = new();
    private readonly WindowKey chrome, code, discord;
    private CompanionService service;
    private Connection connection;

    public ConnectionTests()
    {
        chrome = desktop.Open("Chrome", "Mein Kurs · https://kurs.example/7", new(0, 0, 1920, 1152));
        code = desktop.Open("Code", "Geheim.txt", new(-1920, 0, 1920, 1200));
        discord = desktop.Open("Discord", "Discord", new(-1500, 200, 900, 700), WindowState.Minimized);
        service = new(desktop, folder.Store);
        connection = new(service, cloud, folder.Store, "Schreibtisch");
    }

    public Task InitializeAsync() => Task.CompletedTask;

    public async Task DisposeAsync()
    {
        await connection.DisposeAsync();
        folder.Dispose();
    }

    private Workspace Save(string name) => service.Save(name, desktop.Monitors, Arrangement.Capture(desktop.Read()))!;
    private static string Id(Workspace workspace) => workspace.Id.ToString("D");
    private SharingKind KindOf(Workspace workspace) => connection.Sharings.Single(s => s.Workspace.Id == workspace.Id).Kind;

    private async Task Connect()
    {
        await connection.SignIn("test@example.com", "richtig");
        connection.Allow(service.Workspaces.Select(w => w.Id).ToHashSet());
        await connection.Step();
        await connection.Step();
    }

    /// <summary>As after quitting, an update or a restart of the PC.</summary>
    private async Task Restart()
    {
        await connection.DisposeAsync();
        service = new(desktop, folder.Store);
        connection = new(service, cloud, folder.Store, "Schreibtisch");
    }

    private static async Task<FakeCloud.Sent> Finished(FakeCloud.Sent sent)
    {
        for (var i = 0; i < 400 && sent.Status is "open" or "claimed"; i++) await Task.Delay(5);
        return sent;
    }

    private async Task<FakeCloud.Sent> Ask(RemoteAction action, Workspace? workspace = null, int? revision = null) =>
        await Finished(cloud.Ask(action, workspace is null ? null : Id(workspace), service.Session?.Id, revision ?? (workspace is null ? 1 : service.Find(workspace.Id)!.Revision)));

    // MARK: Account and permission

    [Fact]
    public async Task NothingLeavesThePcWithoutAnAccountOrPermission()
    {
        Save("Programmieren");
        await connection.Step();
        Assert.Equal((ConnectionStatus.SignedOut, 0), (connection.Status, cloud.Log.Count));

        await connection.SignIn(" test@example.com ", "richtig");
        await connection.Step();
        Assert.Equal(ConnectionStatus.NeedsPermission, connection.Status);
        // Only the library was read, to know about equal names.
        Assert.Equal(["signin", "library"], cloud.Log);
    }

    [Fact]
    public async Task AWrongPasswordChangesNothing()
    {
        var error = await Assert.ThrowsAsync<CloudException>(() => connection.SignIn("test@example.com", "falsch"));
        Assert.Equal((CloudFailure.WrongCredentials, ConnectionStatus.SignedOut), (error.Failure, connection.Status));
        cloud.Failure = CloudFailure.Offline;
        Assert.Equal(CloudFailure.Offline, (await Assert.ThrowsAsync<CloudException>(() => connection.SignIn("test@example.com", "richtig"))).Failure);
    }

    [Fact]
    public async Task ThePermissionSurvivesARestartAndNothingIsAddedTwice()
    {
        var work = Save("Programmieren");
        await Connect();
        Assert.Equal((ConnectionStatus.Connected, SharingKind.Shared), (connection.Status, KindOf(work)));
        await Restart();
        Assert.Equal(ConnectionStatus.Connecting, connection.Status);
        await connection.Step();
        Assert.Equal(ConnectionStatus.Connected, connection.Status);
        Assert.Equal(new LibraryEntry(Id(work), "Programmieren"), Assert.Single(cloud.Library));
        Assert.Single(cloud.Log, "add");
        Assert.Single(cloud.Log, "share");
    }

    [Fact]
    public async Task DisconnectingTakesEverythingBackButKeepsTheWorkspaces()
    {
        var work = Save("Programmieren");
        await Connect();
        connection.Disconnect();
        Assert.Equal((ConnectionStatus.SignedOut, null), (connection.Status, connection.Email));
        await connection.Step();
        Assert.Equal((null, null, 0), (cloud.Status, cloud.Account, cloud.Previews.Count));
        Assert.Equal("Programmieren", Assert.Single(service.Workspaces).Name);
        Assert.Equal(OutcomeKind.Done, (await service.Execute(new StartCommand(work.Id, 1, null))).Kind);

        await Connect();
        Assert.Single(cloud.Library);
        Assert.Equal(SharingKind.Shared, KindOf(service.Find(work.Id)!));
    }

    [Fact]
    public async Task DisconnectingOfflineWorksAtOnceAndReachesTheServerLater()
    {
        var work = Save("Programmieren");
        await Connect();
        cloud.Failure = CloudFailure.Offline;
        connection.Disconnect();
        Assert.True(await connection.Step() > TimeSpan.Zero);
        Assert.Equal(ConnectionStatus.SignedOut, connection.Status);
        Assert.NotNull(cloud.Status);
        // Even now nobody can start anything.
        cloud.Failure = null;
        var sent = cloud.Ask(RemoteAction.Start, Id(work), null);
        await connection.TakeCommand();
        Assert.Null(service.Session);
        // Not even a restart lets it be forgotten.
        await Restart();
        Assert.Equal(ConnectionStatus.SignedOut, connection.Status);
        await connection.Step();
        Assert.Equal((null, null, "cancelled"), (cloud.Status, cloud.Account, sent.Status));
    }

    [Fact]
    public async Task AnEndedSessionAsksForThePasswordAndNothingElse()
    {
        Save("Programmieren");
        await Connect();
        cloud.Failure = CloudFailure.SignedOut;
        await connection.Step();
        connection.WakeUp();
        await connection.Step();
        Assert.Equal(ConnectionStatus.Expired, connection.Status);
        cloud.Failure = null;
        await connection.SignIn("test@example.com", "richtig");
        await connection.Step();
        Assert.Equal(ConnectionStatus.Connected, connection.Status);
    }

    [Fact]
    public async Task AnotherAccountStartsWithoutPermissionAndWithoutLinks()
    {
        var work = Save("Programmieren");
        await Connect();
        connection.Disconnect();
        await connection.Step();
        cloud.Library.Clear();
        cloud.Next = new(Guid.NewGuid(), "andere@example.com");
        await connection.SignIn("andere@example.com", "richtig");
        Assert.Equal((ConnectionStatus.NeedsPermission, SharingKind.Waiting), (connection.Status, KindOf(work)));
        Assert.Empty(cloud.Library);
    }

    [Fact]
    public async Task ADatabaseWithoutTheExtensionIsNamedAndTriedAgain()
    {
        Save("Programmieren");
        cloud.Failure = CloudFailure.NotPrepared;
        cloud.Account = FakeCloud.Daniel;
        await Restart();
        connection.Allow(service.Workspaces.Select(w => w.Id).ToHashSet());
        await connection.Step();
        Assert.Equal(ConnectionStatus.NotPrepared, connection.Status);
        cloud.Failure = null;
        await connection.Step();
        Assert.Equal(ConnectionStatus.Connected, connection.Status);
    }

    [Fact]
    public async Task WhatIsStoredHoldsNoSecret()
    {
        Save("Programmieren");
        await Connect();
        var text = File.ReadAllText(Path.Combine(folder.Path, "connection.json"));
        Assert.DoesNotContain("richtig", text);
        Assert.DoesNotContain("example.com", text);
    }

    // MARK: The library

    [Fact]
    public async Task AnEqualNameIsAskedAboutAndStaysHereUntilThen()
    {
        cloud.Library.Add(new("uni", "studium", "books.vertical"));
        var work = Save("Studium");
        await Connect();
        var question = Assert.Single(connection.Sharings);
        Assert.Equal((SharingKind.Question, "uni"), (question.Kind, question.Target!.Id));
        Assert.Single(cloud.Library);
        Assert.Empty(cloud.Previews);

        connection.Decide(work.Id, question.Target, isSame: true);
        await connection.Step();
        Assert.Equal(["uni"], cloud.Previews.Keys);
        Assert.Single(cloud.Library);
        // The library has the say about names.
        Assert.Equal("studium", service.Find(work.Id)!.Name);
        Assert.Equal(SharingKind.Shared, KindOf(work));
    }

    [Fact]
    public async Task AnEqualNameCanAlsoBecomeAnEntryOfItsOwn()
    {
        var work = Save("Studium");
        await Connect();
        // The iPad's untouched example never travelled, but templates may point to it.
        var target = Assert.Single(connection.Sharings).Target!;
        Assert.Equal("study", target.Id);
        connection.Decide(work.Id, target, isSame: false);
        await connection.Step();
        Assert.Equal(new LibraryEntry(Id(work), "Studium (PC)"), Assert.Single(cloud.Library));
        Assert.Equal("Studium (PC)", service.Find(work.Id)!.Name);
        await Restart();
        await connection.Step();
        Assert.Single(cloud.Library);
        Assert.Equal(SharingKind.Shared, KindOf(work));
    }

    [Fact]
    public async Task LinkingAnExampleKeepsItsId()
    {
        var work = Save("Studium");
        await Connect();
        connection.Decide(work.Id, connection.Sharings[0].Target!, isSame: true);
        await connection.Step();
        Assert.Equal(new LibraryEntry("study", "Studium", "books.vertical"), Assert.Single(cloud.Library));
        Assert.Equal(["study"], cloud.Previews.Keys);
    }

    [Fact]
    public async Task ARenameInTheLibraryArrivesWithoutACopy()
    {
        var work = Save("Programmieren");
        await Connect();
        cloud.Change(new(Id(work), "Entwicklung"));
        await connection.Step();
        Assert.Equal(("Entwicklung", 1), (service.Workspaces.Single().Name, service.Workspaces.Single().Revision));
        Assert.Single(cloud.Library);
        Assert.Single(cloud.Log, "share");
    }

    [Fact]
    public async Task ARenameOnThePcReachesTheLibrary()
    {
        var work = Save("Programmieren");
        await Connect();
        cloud.Change(cloud.Library.Single() with { IsArchived = true, Symbol = "books.vertical" });
        await connection.Step();
        cloud.Failure = CloudFailure.Offline;
        service.Edit(new(work.Id, "Abends", null, [.. work.Windows.Select(w => new DraftWindow(w))]));
        // Without a connection the old name in the library doesn't come back, not even after a restart.
        await connection.Step();
        await Restart();
        Assert.Equal("Abends", service.Workspaces.Single().Name);
        cloud.Failure = null;
        await connection.Step();
        await connection.Step();
        Assert.Equal(new LibraryEntry(Id(work), "Abends", "books.vertical", true), Assert.Single(cloud.Library));
        Assert.Equal((work.Id, "Abends", false), (service.Workspaces.Single().Id, service.Workspaces.Single().Name, service.Workspaces.Single().IsRenamed));
        // From then on the library has the say again.
        cloud.Change(cloud.Library.Single() with { Name = "Nachts" });
        await connection.Step();
        Assert.Equal("Nachts", service.Workspaces.Single().Name);
    }

    [Fact]
    public async Task AnArchivedEntryStaysArchived()
    {
        cloud.Library.Add(new("alt", "Programmieren", IsArchived: true));
        var work = Save("Programmieren");
        await Connect();
        connection.Decide(work.Id, connection.Sharings[0].Target!, isSame: true);
        await connection.Step();
        Assert.True(Assert.Single(cloud.Library).IsArchived);
        Assert.Equal(SharingKind.Archived, KindOf(work));
    }

    [Fact]
    public async Task OnlyWhatWasAllowedIsShared()
    {
        var work = Save("Programmieren");
        var secret = Save("Privat");
        await connection.SignIn("test@example.com", "richtig");
        connection.Allow(new HashSet<Guid> { work.Id });
        await connection.Step();
        Assert.Equal([Id(work)], cloud.Previews.Keys);
        Assert.Equal([Id(work)], cloud.Library.Select(e => e.Id));

        // Active, but nobody outside learns which one it is.
        await service.Execute(new StartCommand(secret.Id, 1, null));
        await connection.Step();
        Assert.Equal((null, service.Session!.Id), (cloud.Status!.Workspace, cloud.Status.Session));

        connection.SetShared(work.Id, false);
        await connection.Step();
        Assert.Empty(cloud.Previews);
        Assert.Single(cloud.Library);
    }

    [Fact]
    public async Task ChangesMadeOfflineArriveLater()
    {
        await Connect();
        cloud.Failure = CloudFailure.Offline;
        var work = Save("Programmieren");
        await connection.Step();
        Assert.Equal((ConnectionStatus.Offline, SharingKind.Waiting), (connection.Status, KindOf(work)));
        Assert.Equal(OutcomeKind.Done, (await service.Execute(new StartCommand(work.Id, 1, null))).Kind);
        cloud.Failure = null;
        await connection.Step();
        Assert.Equal((Id(work), PcState.Ready), (cloud.Status!.Workspace, cloud.Status.State));
        service.Delete(work.Id);
        Assert.Equal([Id(work)], cloud.Previews.Keys);
        await service.Execute(new EndCommand(service.Session!.Id, false));
        service.Delete(work.Id);
        await connection.Step();
        Assert.Empty(cloud.Previews);
        // Templates and plans may point to it.
        Assert.Single(cloud.Library);
    }

    [Fact]
    public async Task APreviewHoldsNoTitlesPathsOrDeviceNames()
    {
        Save("Programmieren");
        await Connect();
        var text = PreviewFormat.Write(cloud.Previews.Values.Single().Layout).ToJsonString();
        foreach (var secret in new[] { "Kurs", "kurs.example", "Geheim", @"C:\", ".exe", "DISPLAY" }) Assert.DoesNotContain(secret, text);
        using var json = JsonDocument.Parse(text);
        var monitors = json.RootElement.GetProperty("monitors").EnumerateArray().ToList();
        Assert.Equal(["Linker Monitor", "Hauptmonitor"], monitors.Select(m => m.GetProperty("name").GetString()));
        Assert.Equal([0, 0.5], monitors.Select(m => m.GetProperty("x").GetDouble()));
        Assert.Equal(0.3125, monitors[0].GetProperty("height").GetDouble());
        Assert.Equal("Code", monitors[0].GetProperty("windows")[0].GetProperty("app").GetString());
        Assert.Equal(["app", "x", "y", "width", "height"], monitors[1].GetProperty("windows")[0].EnumerateObject().Select(p => p.Name));
    }

    [Theory]
    [InlineData("Editor", "Editor")]
    [InlineData(@"C:\Users\x\app.exe", "Programm")]
    [InlineData("https://example.com", "Programm")]
    [InlineData("/usr/bin", "Programm")]
    [InlineData(" \t", "Programm")]
    public void ProgramNamesAreCleaned(string name, string expected) => Assert.Equal(expected, PreviewFormat.Label(name, 60));

    // MARK: Commands

    [Fact]
    public async Task StartSwitchAndEndLeadBackToTheVeryFirstDesktop()
    {
        var a = Save("Programmieren");
        desktop.Drag(chrome, new(100, 100, 800, 600));
        desktop.Minimize(code);
        var b = Save("Lesen");
        desktop.Drag(chrome, new(300, 120, 1000, 700), WindowState.Minimized);
        desktop.Drag(code, new(-1700, 90, 1100, 800));
        desktop.Drag(discord, new(200, 200, 900, 700));
        var before = desktop.Read();
        await Connect();
        connection.Start();

        var sent = await Ask(RemoteAction.Start, a);
        Assert.Equal(new(RemoteStatus.Done, null, 2, 2), sent.Result);
        Assert.Equal((Id(a), service.Session!.Id, true), (cloud.Status!.Workspace, cloud.Status.Session, cloud.Status.CanRestore));
        Assert.Equal(new(0, 0, 1920, 1152), desktop[chrome].Frame);

        // A new start while one is active is not what anybody has seen.
        Assert.Equal(RemoteReason.Outdated, (await Finished(cloud.Ask(RemoteAction.Start, Id(b), null))).Result!.Reason);
        Assert.Equal(RemoteStatus.Done, (await Ask(RemoteAction.Switch, b)).Result!.Status);
        Assert.Equal((Id(b), new PixelRect(100, 100, 800, 600)), (cloud.Status!.Workspace, desktop[chrome].Frame));

        Assert.Equal(RemoteStatus.Done, (await Ask(RemoteAction.EndRestore)).Result!.Status);
        Assert.Equal((null, null), (cloud.Status!.Workspace, cloud.Status.Session));
        foreach (var window in before.Windows) Assert.Equal((window.State, window.NormalFrame), (desktop[window.Key].State, desktop[window.Key].NormalFrame));
        Assert.Equal(3, desktop.Read().Windows.Count);
    }

    [Fact]
    public async Task EndingCanKeepTheArrangement()
    {
        var work = Save("Programmieren");
        desktop.Minimize(chrome);
        await Connect();
        await Ask(RemoteAction.Start, work);
        await Ask(RemoteAction.EndKeep);
        Assert.Null(service.Session);
        Assert.NotEqual(WindowState.Minimized, desktop[chrome].State);
    }

    [Fact]
    public async Task MissingWindowsAreCounted()
    {
        var work = Save("Programmieren");
        await Connect();
        desktop.Close(code);
        Assert.Equal(new(RemoteStatus.Partial, null, 1, 2), (await Ask(RemoteAction.Start, work)).Result);
        await Ask(RemoteAction.EndKeep);
        desktop.Close(chrome);
        Assert.Equal((RemoteStatus.Refused, RemoteReason.MissingWindows), ((await Ask(RemoteAction.Start, work)).Result is { } r ? (r.Status, r.Reason!.Value) : default));
        Assert.Null(service.Session);
    }

    [Fact]
    public async Task ThePhoneOpensClosedPrograms()
    {
        var work = Save("Programmieren");
        await Connect();
        desktop.Close(code);
        desktop.Programs["Code"] = () => desktop.Open("Code", "PersonalOS", new(10, 10, 700, 500));
        Assert.Equal(new(RemoteStatus.Done, null, 2, 2), (await Ask(RemoteAction.Start, work)).Result);
        Assert.Equal(1, desktop.Log.Count(l => l == "open Code"));
    }

    [Fact]
    public async Task WhatNeedsALookAtTheDeskIsNotGuessed()
    {
        var work = Save("Programmieren");
        await Connect();
        desktop.Reboot();
        desktop.Rename(desktop.Read().Windows.First(w => w.AppName == "Chrome").Key, "Etwas anderes");
        desktop.Open("Chrome", "Noch eins", new(0, 0, 800, 600));
        Assert.Equal(RemoteReason.Choice, (await Ask(RemoteAction.Start, work)).Result!.Reason);
        desktop.Monitors = [FakeDesktop.Main];
        Assert.Equal(RemoteReason.MissingMonitor, (await Ask(RemoteAction.Start, work)).Result!.Reason);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task ALockedPcSaysSoAndMovesNothing()
    {
        var work = Save("Programmieren");
        await Connect();
        desktop.IsUsable = false;
        await connection.Step();
        Assert.Equal(PcState.Locked, cloud.Status!.State);
        Assert.Equal(RemoteReason.Locked, (await Ask(RemoteAction.Start, work)).Result!.Reason);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task AnOutdatedOrPrivateWorkspaceIsRefused()
    {
        var work = Save("Programmieren");
        await Connect();
        Assert.Equal(RemoteReason.Outdated, (await Ask(RemoteAction.Start, work, revision: 7)).Result!.Reason);
        Assert.Equal(RemoteReason.NotShared, (await Finished(cloud.Ask(RemoteAction.Start, "personal-os", null))).Result!.Reason);
        connection.SetShared(work.Id, false);
        Assert.Equal(RemoteReason.NotShared, (await Ask(RemoteAction.Start, work)).Result!.Reason);
        Assert.Equal(RemoteReason.Outdated, (await Finished(cloud.Ask(RemoteAction.EndKeep, null, Guid.NewGuid()))).Result!.Reason);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task ALostAnswerNeverLeadsToASecondStart()
    {
        var work = Save("Programmieren");
        await Connect();
        // The PC never learns what it has taken over. So nothing happens, and nothing is made up for later.
        cloud.LostAnswer = "claim";
        var lost = cloud.Ask(RemoteAction.Start, Id(work), null);
        for (var i = 0; i < 5; i++) { await connection.TakeCommand(); await connection.Step(); }
        Assert.Equal(("claimed", null), (lost.Status, service.Session));
        await Restart();
        await connection.Step();
        await connection.TakeCommand();
        Assert.Equal(("unclear", null), (lost.Status, service.Session));

        // Carried out, but the confirmation did not get through: it is sent again, the start is not.
        cloud.LostAnswer = "finish";
        var sent = await Ask(RemoteAction.Start, work);
        var moves = desktop.Log.Count;
        await connection.Step();
        await connection.Step();
        Assert.Equal((RemoteStatus.Done, moves), (sent.Result!.Status, desktop.Log.Count));
    }

    [Fact]
    public async Task TheConfirmationWaitsForTheConnection()
    {
        var work = Save("Programmieren");
        await Connect();
        var release = new TaskCompletionSource();
        cloud.Held["finish"] = release.Task;
        var sent = cloud.Ask(RemoteAction.Start, Id(work), null);
        for (var i = 0; i < 400 && service.Session?.Arranged is null; i++) await Task.Delay(5);
        cloud.Failure = CloudFailure.Offline;
        release.SetResult();
        await connection.TakeCommandSettled();
        Assert.Equal("claimed", sent.Status);
        cloud.Failure = null;
        await connection.Step();
        Assert.Equal(RemoteStatus.Done, sent.Result!.Status);
    }

    [Fact]
    public async Task WhatTookTooLongIsNotCarriedOutAnyMore()
    {
        var work = Save("Programmieren");
        await Connect();
        await connection.DisposeAsync();
        var clock = new Clock();
        connection = new(service, cloud, folder.Store, "Schreibtisch", clock);
        await connection.Step();
        var release = new TaskCompletionSource();
        cloud.Held["claim"] = release.Task;
        var sent = cloud.Ask(RemoteAction.Start, Id(work), null);
        await Task.Delay(30);
        // The PC slept while the answer was on its way.
        clock.Offset = TimeSpan.FromMinutes(20);
        release.SetResult();
        Assert.Equal(RemoteReason.TooLate, (await Finished(sent)).Result!.Reason);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task TwoCommandsNeverRunAtTheSameTime()
    {
        var work = Save("Programmieren");
        await Connect();
        int now = 0, most = 0;
        desktop.BeforeChange = () => { most = Math.Max(most, Interlocked.Increment(ref now)); Thread.Sleep(20); Interlocked.Decrement(ref now); };
        await Task.WhenAll(Enumerable.Range(0, 6).Select(_ => connection.TakeCommand()).Append(Finished(cloud.Ask(RemoteAction.Start, Id(work), null))));
        Assert.Single(cloud.Commands, c => c.Result?.Status == RemoteStatus.Done);
        // Windows of one start move together, but there is only one start.
        Assert.Equal(2, desktop.Log.Count(l => l.StartsWith("place")));
    }

    // MARK: Saying what is true

    [Fact]
    public async Task WhatHappensAtThePcIsReportedToo()
    {
        var work = Save("Programmieren");
        await Connect();
        await service.Execute(new StartCommand(work.Id, 1, null));
        await connection.Step();
        Assert.Equal((Id(work), false), (cloud.Status!.Workspace, cloud.Status.IsChanged));

        await Restart();
        desktop.Drag(chrome, new(400, 300, 700, 500));
        service = new(desktop, folder.Store);
        await connection.DisposeAsync();
        connection = new(service, cloud, folder.Store, "Schreibtisch");
        await connection.Step();
        Assert.True(cloud.Status!.IsChanged);

        await service.Execute(new EndCommand(service.Session!.Id, false));
        await connection.Step();
        Assert.Null(cloud.Status!.Session);
    }

    [Fact]
    public async Task ItSaysGoodbyeAndComesBack()
    {
        Save("Programmieren");
        await Connect();
        await connection.Sleep(TimeSpan.FromSeconds(1));
        Assert.Equal(PcState.Offline, cloud.Status!.State);
        await connection.Step();
        Assert.Equal(PcState.Offline, cloud.Status!.State);
        connection.WakeUp();
        await connection.Step();
        Assert.Equal(PcState.Ready, cloud.Status!.State);
    }

    [Fact]
    public async Task WithoutALineItAsksByItself()
    {
        var work = Save("Programmieren");
        cloud.CanListen = false;
        await Connect();
        Assert.Equal(TimeSpan.FromSeconds(3), await connection.Step());
        var sent = cloud.Ask(RemoteAction.Start, Id(work), null);
        await connection.Step();
        Assert.Equal(RemoteStatus.Done, (await Finished(sent)).Result!.Status);
    }

    private sealed class Clock : TimeProvider
    {
        public TimeSpan Offset { get; set; }
        public override long GetTimestamp() => base.GetTimestamp() + (long)(Offset.TotalSeconds * TimestampFrequency);
        public override DateTimeOffset GetUtcNow() => base.GetUtcNow() + Offset;
    }
}

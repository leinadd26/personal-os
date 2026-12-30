namespace PersonalOS.Companion.Tests;

/// <summary>The user's example: course in front, editor on the left, Discord and Spotify beside them.</summary>
public sealed class SessionTests : IDisposable
{
    private readonly TemporaryFolder folder = new();
    private readonly FakeDesktop desktop = FakeDesktop.WithTwoMonitors();
    private readonly WindowKey chrome, code, discord, spotify;
    private CompanionService service;

    public SessionTests()
    {
        service = new(desktop, folder.Store);
        chrome = desktop.Open("Chrome", "Kurs", new(0, 0, 1920, 1152));
        code = desktop.Open("Code", "PersonalOS", new(-1920, 0, 1920, 1200));
        discord = desktop.Open("Discord", "Discord", new(-1500, 200, 900, 700), WindowState.Minimized);
        spotify = desktop.Open("Spotify", "Spotify", new(200, 100, 1200, 800), WindowState.Minimized);
    }

    public void Dispose() => folder.Dispose();

    private Workspace Save(string name) => service.Save(name, desktop.Monitors, Arrangement.Capture(desktop.Read()))!;

    private Task<Outcome> Start(Workspace workspace, bool allowMissing = false, bool allowOther = false, Dictionary<Guid, WindowKey>? chosen = null)
    {
        var now = service.Find(workspace.Id)!;
        return service.Execute(new StartCommand(now.Id, now.Revision, service.Session?.Id, chosen, allowMissing, allowOther));
    }

    private Task<Outcome> End(bool restore) => service.Execute(new EndCommand(service.Session?.Id, restore));

    /// <summary>The desktop before the start: Discord on the left, Spotify in front, the work minimized.</summary>
    private DesktopSnapshot Relax()
    {
        desktop.Drag(chrome, new(300, 120, 1000, 700), WindowState.Minimized);
        desktop.Drag(code, new(-1700, 90, 1100, 800), WindowState.Minimized);
        desktop.Drag(discord, new(-1500, 200, 900, 700));
        desktop.Drag(spotify, new(200, 100, 1200, 800));
        return desktop.Read();
    }

    private void AssertSame(DesktopSnapshot expected)
    {
        foreach (var window in expected.Windows)
        {
            var now = desktop[window.Key];
            Assert.Equal((window.AppName, window.State, window.NormalFrame), (now.AppName, now.State, now.NormalFrame));
        }
    }

    [Fact]
    public async Task StartArrangesAndMinimizesAndEndBringsEverythingBack()
    {
        var work = Save("Programmieren");
        var before = Relax();
        var outcome = await Start(work);
        Assert.Equal((OutcomeKind.Done, 2, 2, 2), (outcome.Kind, outcome.Arranged, outcome.Total, outcome.Minimized));
        Assert.Equal(new(-1920, 0, 1920, 1200), desktop[code].Frame);
        Assert.Equal(new(0, 0, 1920, 1152), desktop[chrome].Frame);
        Assert.Equal(WindowState.Minimized, desktop[discord].State);
        Assert.Equal(WindowState.Minimized, desktop[spotify].State);
        Assert.Equal(work.Id, service.Active!.Id);

        Assert.Equal(OutcomeKind.Done, (await End(restore: true)).Kind);
        AssertSame(before);
        Assert.Null(service.Session);
    }

    [Fact]
    public async Task ASwitchKeepsTheOriginalDesktop()
    {
        var work = Save("Programmieren");
        desktop.Drag(chrome, new(0, 0, 960, 1152), WindowState.Minimized);
        desktop.Drag(discord, new(0, 0, 960, 1152));
        var talk = Save("Besprechung");
        var before = Relax();

        await Start(work);
        var session = service.Session!.Id;
        Assert.Equal(OutcomeKind.Done, (await Start(talk)).Kind);
        Assert.Equal(session, service.Session.Id);
        Assert.Equal(WindowState.Minimized, desktop[chrome].State);
        Assert.Equal(new(0, 0, 960, 1152), desktop[discord].Frame);

        await End(restore: true);
        AssertSame(before);
    }

    [Fact]
    public async Task ASwitchCanBeTakenBackAloneAndTheOriginalDesktopRemains()
    {
        var work = Save("Programmieren");
        desktop.Drag(chrome, new(0, 0, 960, 1152), WindowState.Minimized);
        var talk = Save("Besprechung");
        var before = Relax();
        await Start(work);
        var working = desktop.Read();
        await Start(talk);
        await service.Execute(new UndoStartCommand(service.Session!.Id));
        AssertSame(working);
        Assert.Equal(work.Id, service.Active!.Id);
        await End(restore: true);
        AssertSame(before);
    }

    [Fact]
    public async Task KeepingTheArrangementMovesNothing()
    {
        var work = Save("Programmieren");
        Relax();
        await Start(work);
        desktop.Log.Clear();
        await End(restore: false);
        Assert.Empty(desktop.Log);
        Assert.Null(service.Session);
    }

    [Fact]
    public async Task NewWindowsAreMinimizedAndClosedOnesStayClosed()
    {
        var work = Save("Programmieren");
        Relax();
        await Start(work);
        var note = desktop.Open("Editor", "Neue Notiz*", new(400, 300, 600, 400));
        desktop.Close(discord);
        Assert.Equal(OutcomeKind.Done, (await End(restore: true)).Kind);
        Assert.Equal(WindowState.Minimized, desktop[note].State);
        Assert.DoesNotContain(desktop.Read().Windows, w => w.Key == discord);
        Assert.Equal(WindowState.Normal, desktop[spotify].State);
    }

    [Fact]
    public async Task AMaximizedWindowComesBackMaximizedOnItsMonitor()
    {
        var work = Save("Programmieren");
        Relax();
        desktop.Close(discord);
        var player = desktop.Open("Player", "Film", new(-1800, 50, 800, 600), WindowState.Maximized);
        await Start(work);
        Assert.Equal(WindowState.Minimized, desktop[player].State);
        await End(restore: true);
        Assert.Equal((WindowState.Maximized, FakeDesktop.Left.WorkArea), (desktop[player].State, desktop[player].Frame));
        Assert.Equal(new(-1800, 50, 800, 600), desktop[player].NormalFrame);
    }

    [Fact]
    public async Task AMissingMonitorIsReportedBeforeAnythingChanges()
    {
        var work = Save("Programmieren");
        Relax();
        desktop.Monitors = [FakeDesktop.Main];
        desktop.Log.Clear();
        Assert.Equal(OutcomeKind.MonitorMissing, (await Start(work)).Kind);
        Assert.Empty(desktop.Log);
        Assert.Null(service.Session);

        Assert.Equal(OutcomeKind.Done, (await Start(work, allowOther: true)).Kind);
        Assert.Equal(desktop[code].Frame, desktop[code].Frame.Inside(FakeDesktop.Main.WorkArea));
    }

    [Fact]
    public async Task AMonitorUnpluggedDuringTheSessionLeavesNoWindowOutside()
    {
        var work = Save("Programmieren");
        Relax();
        await Start(work);
        desktop.Monitors = [FakeDesktop.Main];
        await End(restore: true);
        Assert.Equal(desktop[discord].Frame, desktop[discord].Frame.Inside(FakeDesktop.Main.WorkArea));
    }

    [Fact]
    public async Task MissingWindowsAreReportedFirstAndPartlyArrangedOnRequest()
    {
        var work = Save("Programmieren");
        var before = Relax();
        desktop.Close(code);
        desktop.Log.Clear();
        Assert.Equal(OutcomeKind.WindowMissing, (await Start(work)).Kind);
        Assert.Empty(desktop.Log);

        var outcome = await Start(work, allowMissing: true);
        Assert.Equal((OutcomeKind.Partial, 1, 2), (outcome.Kind, outcome.Arranged, outcome.Total));
        Assert.Equal(("Code", Problem.Missing), (outcome.Problems![0].AppName, outcome.Problems[0].Problem));
        await service.Execute(new UndoStartCommand(service.Session!.Id));
        AssertSame(before with { Windows = [.. before.Windows.Where(w => w.Key != code)] });
        Assert.Null(service.Session);
    }

    [Fact]
    public async Task NothingStartsWithoutAnyWindow()
    {
        var work = Save("Programmieren");
        desktop.Close(code);
        desktop.Close(chrome);
        Assert.Equal(OutcomeKind.WindowMissing, (await Start(work, allowMissing: true)).Kind);
        Assert.Null(service.Session);
    }

    // MARK: Opening programs

    private void Hurry() => service = new(desktop, folder.Store)
    {
        Patience = new() { Limit = TimeSpan.FromMilliseconds(1200), Steady = TimeSpan.FromMilliseconds(60), Pause = TimeSpan.FromMilliseconds(5) },
    };

    private static void Later(int milliseconds, Action action) => _ = Task.Delay(milliseconds).ContinueWith(_ => action());

    [Fact]
    public async Task ClosedProgramsAreOpenedAndArranged()
    {
        Hurry();
        var work = Save("Programmieren");
        Relax();
        desktop.Close(code);
        desktop.Close(chrome);
        var before = desktop.Read();
        desktop.Programs["Code"] = () => Later(150, () => desktop.Open("Code", "Willkommen", new(10, 10, 700, 500)));
        desktop.Programs["Chrome"] = () => Later(50, () => desktop.Open("Chrome", "Neuer Tab", new(30, 10, 700, 500)));
        Assert.Null(service.Check(work).Obstacle);
        var outcome = await Start(work);
        Assert.Equal((OutcomeKind.Done, 2, 2, 2), (outcome.Kind, outcome.Arranged, outcome.Total, outcome.Minimized));
        var windows = desktop.Read().Windows;
        Assert.Equal(new(-1920, 0, 1920, 1200), windows.Single(w => w.AppName == "Code").Frame);
        Assert.Equal(new(0, 0, 1920, 1152), windows.Single(w => w.AppName == "Chrome").Frame);
        Assert.Equal(1, desktop.Log.Count(l => l == "open Code"));

        // Back to the desktop from before: what was opened stays open, minimized.
        Assert.Equal(OutcomeKind.Done, (await End(restore: true)).Kind);
        AssertSame(before);
        Assert.All(desktop.Read().Windows.Where(w => w.AppName is "Code" or "Chrome"), w => Assert.Equal(WindowState.Minimized, w.State));
    }

    [Fact]
    public async Task AProgramThatStaysAwayIsReportedAndTheRestIsArranged()
    {
        Hurry();
        var work = Save("Programmieren");
        desktop.Close(code);
        desktop.Programs["Code"] = () => { };
        var outcome = await Start(work);
        Assert.Equal((OutcomeKind.Partial, 1, 2), (outcome.Kind, outcome.Arranged, outcome.Total));
        Assert.Equal(("Code", Problem.NotOpened), (outcome.Problems!.Single().AppName, outcome.Problems!.Single().Problem));
    }

    [Fact]
    public async Task IfNothingOpensTheDesktopStays()
    {
        Hurry();
        var work = Save("Programmieren");
        var before = Relax();
        desktop.Close(code);
        desktop.Close(chrome);
        desktop.Programs["Code"] = desktop.Programs["Chrome"] = () => { };
        Assert.Equal(OutcomeKind.Failed, (await Start(work)).Kind);
        Assert.Null(service.Session);
        AssertSame(before with { Windows = [.. before.Windows.Where(w => w.Key != code && w.Key != chrome)] });
    }

    /// <summary>As Discord does: a small window first, then the real one.</summary>
    [Fact]
    public async Task AWindowThatMakesWayIsFollowed()
    {
        Hurry();
        var work = Save("Programmieren");
        desktop.Close(code);
        desktop.Programs["Code"] = () =>
        {
            var splash = desktop.Open("Code", "Wird geladen", new(500, 500, 300, 300));
            desktop.AfterPlacing[splash] = () => { desktop.Close(splash); Later(100, () => desktop.Open("Code", "PersonalOS", new(10, 10, 700, 500))); };
        };
        var outcome = await Start(work);
        Assert.Equal((OutcomeKind.Done, 2), (outcome.Kind, outcome.Arranged));
        var window = desktop.Read().Windows.Single(w => w.AppName == "Code");
        Assert.Equal(new(-1920, 0, 1920, 1200), window.Frame);
        Assert.Contains(window.Key, service.Session!.Placed);
    }

    /// <summary>Some programs put their window back where it was last, a moment after it appeared.</summary>
    [Fact]
    public async Task AWindowThatMovesItselfIsPutBack()
    {
        Hurry();
        var work = Save("Programmieren");
        desktop.Close(code);
        desktop.Programs["Code"] = () =>
        {
            var window = desktop.Open("Code", "PersonalOS", new(10, 10, 700, 500));
            desktop.AfterPlacing[window] = () => desktop.Drag(window, new(77, 77, 640, 480));
        };
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Equal(new(-1920, 0, 1920, 1200), desktop.Read().Windows.Single(w => w.AppName == "Code").Frame);
    }

    [Fact]
    public async Task TwoWindowsOfOneProgramAreOpenedOneAfterTheOther()
    {
        Hurry();
        var second = desktop.Open("Code", "Karo", new(0, 0, 900, 900));
        var work = Save("Zwei Projekte");
        desktop.Close(code);
        desktop.Close(second);
        var titles = new Queue<string>(["Karo", "PersonalOS"]);
        desktop.Programs["Code"] = () => desktop.Open("Code", titles.Dequeue(), new(10, 10, 700, 500));
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        // By their titles, not by who came first.
        Assert.Equal(new(0, 0, 900, 900), desktop.Read().Windows.Single(w => w.Title == "Karo").Frame);
        Assert.Equal(new(-1920, 0, 1920, 1200), desktop.Read().Windows.Single(w => w.Title == "PersonalOS").Frame);
    }

    // MARK: The same project and the same tabs

    [Fact]
    public async Task TheSavedProjectIsOpenedAndAnotherOneStaysAsItIs()
    {
        Hurry();
        (desktop.Projects["PersonalOS"], desktop.Projects["Karo"]) = ("file:///c%3A/PersonalOS", "file:///c%3A/Karo");
        var work = Save("Programmieren");
        Assert.Equal("file:///c%3A/PersonalOS", work.Windows.Single(w => w.AppName == "Code").Content!.Project);
        // Reread from the disk.
        Hurry();
        desktop.Close(code);
        var other = desktop.Open("Code", "Karo", new(50, 50, 800, 600));
        desktop.Programs["Code"] = () => desktop.Open("Code", "PersonalOS", new(10, 10, 700, 500));
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Equal(["file:///c%3A/PersonalOS"], desktop.Opened.Select(c => c?.Project));
        Assert.Equal(WindowState.Minimized, desktop[other].State);
        Assert.Equal(new(-1920, 0, 1920, 1200), desktop.Read().Windows.Single(w => w.Title == "PersonalOS").Frame);

        // Still open the next time: nothing is opened twice, whatever its title says now.
        await End(restore: false);
        desktop.Projects["main.ts"] = "file:///c%3A/PersonalOS";
        desktop.Close(desktop.Read().Windows.Single(w => w.Title == "PersonalOS").Key);
        desktop.Open("Code", "main.ts", new(10, 10, 700, 500));
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Single(desktop.Opened);
    }

    [Fact]
    public void AWorkspaceFromBeforeLearnsItsProjectFromTheTitle()
    {
        var work = Save("Programmieren");
        Assert.All(work.Windows, w => Assert.Null(w.Content));
        desktop.Projects["PersonalOS"] = "file:///c%3A/PersonalOS";
        desktop.Close(code);
        desktop.Open("Code", "Karo", new(50, 50, 800, 600));
        desktop.Programs["Code"] = () => { };
        var match = service.Check(work).Windows.Single(w => w.Saved.AppName == "Code");
        Assert.Equal((MatchKind.Missing, "file:///c%3A/PersonalOS"), (match.Kind, match.Saved.Content?.Project));
    }

    [Fact]
    public async Task EveryProjectIsAskedForEvenIfTheProgramBringsWindowsOfItsOwn()
    {
        Hurry();
        foreach (var name in new[] { "PersonalOS", "Karo", "Alt" }) desktop.Projects[name] = "file:///" + name;
        var second = desktop.Open("Code", "Karo", new(0, 0, 900, 900));
        var work = Save("Zwei Projekte");
        desktop.Close(code);
        desktop.Close(second);
        desktop.Programs["Code"] = () =>
        {
            if (desktop.Opened.Count == 1) desktop.Open("Code", "Alt", new(10, 10, 700, 500));
            desktop.Open("Code", desktop.Opened[^1]!.Project![8..], new(10, 10, 700, 500));
        };
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Equal(["file:///Karo", "file:///PersonalOS"], desktop.Opened.Select(c => c!.Project).Order());
        Assert.Equal(new(0, 0, 900, 900), desktop.Read().Windows.Single(w => w.Title == "Karo").Frame);
        Assert.Equal(WindowState.Minimized, desktop.Read().Windows.Single(w => w.Title == "Alt").State);
    }

    [Fact]
    public async Task TabsOfAnOldWorkspaceAreOpenedAgain()
    {
        Hurry();
        const string app = "chrome.exe|chrome";
        desktop.Close(chrome);
        var browser = desktop.Open("Chrome", "Kurs", new(0, 0, 1920, 1152), appId: app);
        var work = Save("Lernen");
        // As version 13.2 noted them.
        work = service.Edit(new(work.Id, null, null, [.. work.Windows.Select(w => w.AppName == "Chrome"
            ? new DraftWindow(w with { Content = new(Tabs: ["https://kurs.example/4", "https://docs.example/"], ActiveTab: 1) }, HasNewContent: true) : new(w))]))!;

        // Browsed on in the same window: it stays the one.
        desktop.Tabs = new() { [browser] = [desktop.Tab("https://kurs.example/5")] };
        Assert.Equal(browser, service.Check(work).Windows.Single(w => w.Saved.AppName == "Chrome").Window?.Key);

        desktop.Close(browser);
        var mail = desktop.Open("Chrome", "Mail", new(40, 40, 900, 700), appId: app);
        desktop.Tabs = new() { [mail] = [desktop.Tab("https://mail.example/")] };
        desktop.Programs["Chrome"] = () => desktop.Open("Chrome", "Kurs", new(10, 10, 700, 500), appId: app);
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Equal((2, 1), (desktop.Opened.Single()!.Tabs!.Count, desktop.Opened.Single()!.ActiveTab));
        Assert.Equal(WindowState.Minimized, desktop[mail].State);

        // After a restart of Chrome the window is another one, but shows the same.
        await End(restore: false);
        desktop.Close(desktop.Read().Windows.Single(w => w.Title == "Kurs").Key);
        var again = desktop.Open("Chrome", "Irgendwas", new(0, 0, 500, 500), appId: app);
        desktop.Tabs[again] = [desktop.Tab("https://docs.example/#ende")];
        Assert.Equal(again, service.Check(service.Find(work.Id)!).Windows.Single(w => w.Saved.AppName == "Chrome").Window?.Key);
    }

    [Fact]
    public async Task NothingIsOpenedWhileSomethingElseStandsInTheWay()
    {
        Hurry();
        var work = Save("Programmieren");
        desktop.Close(code);
        desktop.Programs["Code"] = () => desktop.Open("Code", "PersonalOS", new(0, 0, 700, 500));
        desktop.Monitors = [FakeDesktop.Main];
        Assert.Equal(OutcomeKind.MonitorMissing, (await Start(work)).Kind);
        desktop.Monitors = [FakeDesktop.Left, FakeDesktop.Main];
        desktop.IsUsable = false;
        Assert.Equal(OutcomeKind.Locked, (await Start(work)).Kind);
        desktop.IsUsable = true;
        await service.Execute(new StartCommand(work.Id, 7, null));
        Assert.DoesNotContain("open Code", desktop.Log);

        // Locked while the program was on its way.
        desktop.Programs["Code"] = () => Later(20, () => desktop.IsUsable = false);
        Assert.Equal(OutcomeKind.Locked, (await Start(work)).Kind);
        Assert.Null(service.Session);
    }

    [Fact]
    public async Task AnUnclearWindowIsAskedForOnceAndThenRemembered()
    {
        var work = Save("Programmieren");
        desktop.Close(chrome);
        desktop.Open("Chrome", "Mail", new(0, 0, 900, 900));
        var course = desktop.Open("Chrome", "Anderer Kurs", new(0, 0, 900, 900));
        Assert.Equal(OutcomeKind.NeedsChoice, (await Start(work)).Kind);
        var slot = work.Windows.Single(w => w.AppName == "Chrome").Id;
        Assert.Equal(OutcomeKind.Done, (await Start(work, chosen: new() { [slot] = course })).Kind);
        Assert.Equal(1, service.Find(work.Id)!.Revision);
        await End(restore: true);
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Contains(course, service.Session!.Placed);
    }

    [Fact]
    public async Task AnotherProgramCanTakeAPlaceAndThatIsANewRevision()
    {
        var work = Save("Programmieren");
        desktop.Close(chrome);
        var edge = desktop.Open("Edge", "Kurs", new(0, 0, 900, 900));
        var slot = work.Windows.Single(w => w.AppName == "Chrome").Id;
        Assert.Equal(OutcomeKind.Done, (await Start(work, chosen: new() { [slot] = edge })).Kind);
        var now = service.Find(work.Id)!;
        Assert.Equal((2, "Edge"), (now.Revision, now.Windows.Single(w => w.Id == slot).AppName));
        Assert.Equal(2, service.Session!.WorkspaceRevision);
    }

    [Fact]
    public async Task WhatRefusesToMoveIsNamed()
    {
        var work = Save("Programmieren");
        Relax();
        desktop.Stubborn[code] = MoveResult.Refused;
        var outcome = await Start(work);
        Assert.Equal((OutcomeKind.Partial, 1), (outcome.Kind, outcome.Arranged));
        Assert.Equal(new WindowProblem("Code", "PersonalOS", Problem.Protected), Assert.Single(outcome.Problems!));
    }

    [Fact]
    public async Task IfNothingMovesTheDesktopStaysAndNothingIsActive()
    {
        var work = Save("Programmieren");
        var before = Relax();
        desktop.Stubborn[code] = desktop.Stubborn[chrome] = MoveResult.NotResponding;
        Assert.Equal(OutcomeKind.Failed, (await Start(work)).Kind);
        Assert.Null(service.Session);
        AssertSame(before);
    }

    [Fact]
    public async Task OutdatedCommandsChangeNothing()
    {
        var work = Save("Programmieren");
        desktop.Log.Clear();
        Assert.Equal(OutcomeKind.Outdated, (await service.Execute(new StartCommand(work.Id, 7, null))).Kind);
        Assert.Equal(OutcomeKind.Outdated, (await service.Execute(new StartCommand(work.Id, 1, Guid.NewGuid()))).Kind);
        Assert.Equal(OutcomeKind.Outdated, (await service.Execute(new EndCommand(null, true))).Kind);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task ALockedPcIsLeftAlone()
    {
        var work = Save("Programmieren");
        desktop.IsUsable = false;
        Assert.Equal(OutcomeKind.Locked, (await Start(work)).Kind);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task ASecondClickWhileMovingIsRefused()
    {
        var work = Save("Programmieren");
        Relax();
        using var moving = new ManualResetEventSlim();
        using var goOn = new ManualResetEventSlim();
        desktop.BeforeChange = () => { moving.Set(); goOn.Wait(); };
        var first = Start(work);
        moving.Wait();
        Assert.Equal(OutcomeKind.Busy, (await Start(work)).Kind);
        goOn.Set();
        Assert.Equal(OutcomeKind.Done, (await first).Kind);
    }

    [Fact]
    public async Task TheWayBackIsSavedBeforeTheFirstWindowMoves()
    {
        var work = Save("Programmieren");
        var before = Relax();
        Session? saved = null;
        desktop.BeforeChange = () => { desktop.BeforeChange = null; saved = folder.Store.LoadSession(); };
        await Start(work);
        Assert.Equal(before.Windows.Select(w => (w.Key, w.State, w.NormalFrame)), saved!.Original.Windows.Select(w => (w.Key, w.State, w.NormalFrame)));

        // The companion was ended in between: the session goes on.
        service = new(desktop, folder.Store);
        Assert.Equal(work.Id, service.Active!.Id);
        await End(restore: true);
        AssertSame(before);
    }

    /// <summary>The companion ends and starts again, by hand or for an update.</summary>
    private void Restart()
    {
        desktop.Log.Clear();
        service = new(desktop, folder.Store);
    }

    private void AssertOriginal(DesktopSnapshot expected) => Assert.Equal(
        expected.Windows.Select(w => (w.Key, w.State, w.Frame, w.NormalFrame)),
        folder.Store.LoadSession()!.Original.Windows.Select(w => (w.Key, w.State, w.Frame, w.NormalFrame)));

    [Fact]
    public async Task AfterAnUpdateAnUntouchedDesktopIsConfirmed()
    {
        var work = Save("Programmieren");
        Relax();
        await Start(work);
        // Beside the workspace, so no change to it.
        desktop.Open("Editor", "Notiz", new(300, 300, 500, 400));
        Restart();
        Assert.Empty(service.ReviewSession());
        // From now on a window may be moved without remarks, as before the update.
        desktop.Drag(chrome, new(100, 100, 800, 600));
        Assert.Empty(service.ReviewSession());
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task WhatChangedIsNamedAndNothingIsTouched()
    {
        var work = Save("Programmieren");
        var before = Relax();
        await Start(work);
        desktop.Drag(chrome, new(200, 100, 900, 700));
        desktop.Drag(code, new(-1920, 0, 1920, 1200), WindowState.Minimized);
        var file = File.ReadAllText(Path.Combine(folder.Path, "session.json"));
        var changed = desktop.Read();
        Restart();
        Assert.Equal([new("Chrome", Drift.Moved), new("Code", Drift.Minimized)], service.ReviewSession().OrderBy(d => d.AppName));
        // Still so the next time somebody looks.
        Assert.Equal(2, service.ReviewSession().Count);
        Assert.Empty(desktop.Log);
        Assert.Equal(changed.Windows, desktop.Read().Windows);
        Assert.Equal(file, File.ReadAllText(Path.Combine(folder.Path, "session.json")));
        AssertOriginal(before);
    }

    [Fact]
    public async Task ApplyingAgainKeepsTheOriginalDesktop()
    {
        var work = Save("Programmieren");
        var before = Relax();
        await Start(work);
        var session = service.Session!.Id;
        desktop.Drag(chrome, new(200, 100, 900, 700));
        desktop.Drag(spotify, new(50, 50, 500, 500));
        Restart();
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Equal(new(0, 0, 1920, 1152), desktop[chrome].Frame);
        Assert.Empty(service.ReviewSession());
        Assert.Equal(session, service.Session!.Id);
        AssertOriginal(before);
        Restart();
        Assert.Empty(service.ReviewSession());
        await End(restore: true);
        AssertSame(before);
    }

    [Fact]
    public async Task ApplyingAgainCanBeTakenBack()
    {
        var work = Save("Programmieren");
        var before = Relax();
        await Start(work);
        desktop.Drag(chrome, new(200, 100, 900, 700));
        Restart();
        var changed = desktop.Read();
        await Start(work);
        await service.Execute(new UndoStartCommand(service.Session!.Id));
        AssertSame(changed);
        Assert.Equal(work.Id, service.Active!.Id);
        Assert.Equal(new("Chrome", Drift.Moved), Assert.Single(service.ReviewSession()));
        AssertOriginal(before);
    }

    [Fact]
    public async Task IfApplyingAgainFailsNothingIsLost()
    {
        var work = Save("Programmieren");
        var before = Relax();
        await Start(work);
        desktop.Drag(chrome, new(200, 100, 900, 700));
        Restart();
        desktop.Stubborn[code] = desktop.Stubborn[chrome] = MoveResult.NotResponding;
        Assert.Equal(OutcomeKind.Failed, (await Start(work)).Kind);
        Assert.Single(service.ReviewSession());
        AssertOriginal(before);
    }

    [Fact]
    public async Task TheComparisonIsWithHowItReallyTurnedOut()
    {
        var work = Save("Programmieren");
        Relax();
        // The editor was not there and Chrome settled a little beside its place.
        desktop.Close(code);
        await Start(work, allowMissing: true);
        desktop.Drag(chrome, new(0, 0, 1912, 1146));
        Restart();
        Assert.Empty(service.ReviewSession());
    }

    [Fact]
    public async Task AWindowThatHangsHalfOutsideHasMoved()
    {
        var work = Save("Programmieren");
        await Start(work);
        desktop.Drag(chrome, new(0, 500, 1920, 1152));
        Restart();
        Assert.Equal(new("Chrome", Drift.Moved), Assert.Single(service.ReviewSession()));
    }

    [Fact]
    public async Task ASessionOfAnOlderVersionIsComparedWithItsWorkspace()
    {
        var work = Save("Programmieren");
        await Start(work);
        folder.Store.SaveSession(service.Session! with { Arranged = null });
        Restart();
        Assert.Empty(service.ReviewSession());
        folder.Store.SaveSession(service.Session!);
        desktop.Drag(code, new(-1000, 0, 900, 900));
        Restart();
        Assert.Equal(new("Code", Drift.Moved), Assert.Single(service.ReviewSession()));
    }

    [Fact]
    public async Task AWorkspaceSavedAnewDuringTheSessionCounts()
    {
        var work = Save("Programmieren");
        await Start(work);
        desktop.Drag(chrome, new(0, 0, 960, 1152));
        service.Save("Programmieren", desktop.Monitors, Arrangement.Capture(desktop.Read()), work.Id);
        Restart();
        Assert.Empty(service.ReviewSession());
    }

    [Fact]
    public async Task AMissingMonitorIsAChangeToo()
    {
        var work = Save("Programmieren");
        await Start(work);
        desktop.Monitors = [FakeDesktop.Main];
        desktop.Drag(code, new(100, 100, 1500, 900));
        Restart();
        Assert.Equal(new("Code", Drift.Moved), Assert.Single(service.ReviewSession()));
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task AfterARestartOfThePcItCanBeAppliedAgainButNoOldDesktopComesBack()
    {
        var work = Save("Programmieren");
        var before = Relax();
        await Start(work);
        desktop.Reboot();
        desktop.Close(desktop.Read().Windows.Single(w => w.AppName == "Code").Key);
        Restart();
        Assert.Equal([new("Chrome", Drift.Reopened), new("Code", Drift.Closed)], service.ReviewSession().OrderBy(d => d.AppName));
        Assert.False(service.CanRestore);
        Assert.Equal(OutcomeKind.NothingToRestore, (await End(restore: true)).Kind);
        Assert.Empty(desktop.Log);
        AssertOriginal(before);

        desktop.Open("Code", "PersonalOS", new(100, 100, 800, 600));
        Assert.Equal(OutcomeKind.Done, (await Start(work)).Kind);
        Assert.Empty(service.ReviewSession());
        AssertOriginal(before);
        Assert.False(service.CanRestore);
        Assert.Equal(OutcomeKind.Done, (await End(restore: false)).Kind);
        Assert.Null(folder.Store.LoadSession());
    }

    [Fact]
    public void NamesAreNeverOverwrittenByAccident()
    {
        var work = Save("Programmieren");
        var windows = Arrangement.Capture(desktop.Read());
        Assert.Null(service.Save(" programmieren ", desktop.Monitors, windows));
        Assert.Null(service.Save("  ", desktop.Monitors, windows));
        Assert.Null(service.Save("Leer", desktop.Monitors, []));
        var replaced = service.Save("Programmieren", desktop.Monitors, [windows[0]], work.Id)!;
        Assert.Equal((work.Id, 2, 1), (replaced.Id, replaced.Revision, replaced.Windows.Count));
        Assert.Single(service.Workspaces);
    }

    [Fact]
    public async Task AnActiveWorkspaceCannotBeDeleted()
    {
        var work = Save("Programmieren");
        await Start(work);
        Assert.False(service.Delete(work.Id));
        await End(restore: false);
        Assert.True(service.Delete(work.Id));
        Assert.Empty(folder.Store.LoadWorkspaces());
    }

    [Fact]
    public void WorkspacesSurviveARestartUnchanged()
    {
        var work = Save("Programmieren");
        var loaded = Assert.Single(folder.Store.LoadWorkspaces());
        Assert.Equal((work.Id, work.Name, work.Revision, work.SavedAt), (loaded.Id, loaded.Name, loaded.Revision, loaded.SavedAt));
        Assert.Equal(work.Windows, loaded.Windows);
        Assert.Equal(work.Monitors, loaded.Monitors);
    }

    [Fact]
    public void AnUnreadableFileIsPutAsideNotOverwritten()
    {
        File.WriteAllText(Path.Combine(folder.Path, "workspaces.json"), "{ kaputt");
        Assert.Empty(folder.Store.LoadWorkspaces());
        Assert.Single(Directory.GetFiles(folder.Path, "*.unlesbar"));
        File.WriteAllText(Path.Combine(folder.Path, "workspaces.json"), """{ "version": 99, "workspaces": [] }""");
        Assert.Empty(folder.Store.LoadWorkspaces());
        Assert.Equal(2, Directory.GetFiles(folder.Path, "*.unlesbar").Length);
    }
}

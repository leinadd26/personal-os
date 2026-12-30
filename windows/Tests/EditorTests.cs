using System.Text.Json.Nodes;
using PersonalOS.Companion.Core.Cloud;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

/// <summary>Changing a workspace that is there, its pages and what is read on them.</summary>
public sealed class EditorTests : IDisposable
{
    private const string Chapter3 = "https://kurs.example/teil-3", Chapter4 = "https://kurs.example/teil-4";
    private static readonly ReadingSpot Spot = new(1200, 5000, "h2", "Listen", 0, 40);
    private readonly TemporaryFolder folder = new();
    private readonly FakeDesktop desktop = FakeDesktop.WithTwoMonitors();
    private readonly CompanionService service;
    private readonly WindowKey chrome, code;
    private Workspace workspace;

    public EditorTests()
    {
        code = desktop.Open("Code", "Projekt", new(-1920, 0, 1920, 1200));
        desktop.Projects["Projekt"] = "file:///d/projekt";
        chrome = Chrome("Kurs", new(0, 0, 1920, 1152));
        desktop.Tabs = new() { [chrome] = [desktop.Tab("https://mail.example/", "Mail"), desktop.Tab(Chapter3, "Teil 3", isActive: true)] };
        service = new(desktop, folder.Store) { Patience = new() { Steady = TimeSpan.FromMilliseconds(20), Pause = TimeSpan.FromMilliseconds(5), Limit = TimeSpan.FromSeconds(3), Browser = TimeSpan.FromMilliseconds(300) } };
        workspace = service.Save("Lernen", desktop.Monitors, Arrangement.Capture(desktop.Read()))!;
    }

    public void Dispose() => folder.Dispose();

    private WindowKey Chrome(string title, PixelRect frame, WindowState state = WindowState.Normal) => desktop.Open("Google Chrome", title + " - Google Chrome", frame, state, appId: "chrome.exe|chrome");
    private SavedWindow Window(string app) => service.Find(workspace.Id)!.Windows.Single(w => w.AppName == app);
    private PageTarget Page => Window("Google Chrome").Content!.Page!;
    private static PageTarget Target(PageKind kind, string url = Chapter3) => new(Guid.NewGuid(), kind, url, "Teil");

    private Workspace? Edit(Func<SavedWindow, DraftWindow?>? change = null, string? name = null, IReadOnlyList<MonitorInfo>? monitors = null) =>
        service.Edit(new(workspace.Id, name, monitors, [.. service.Find(workspace.Id)!.Windows.Select(w => change is null ? new(w) : change(w)).OfType<DraftWindow>()]));

    private void Choose(PageTarget page) => workspace = Edit(w => w.AppName == "Code" ? new(w) : new(w with { Content = new(Page: page) }, HasNewContent: true))!;

    private Task<Outcome> Start() => service.Execute(new StartCommand(workspace.Id, service.Find(workspace.Id)!.Revision, service.Session?.Id));

    // MARK: Editing

    [Fact]
    public void ANewEntryKeepsNoTabsButTheProject()
    {
        Assert.Null(Window("Google Chrome").Content);
        Assert.Equal("file:///d/projekt", Window("Code").Content!.Project);
    }

    [Fact]
    public void EditingWorksWhateverTheDesktopLooksLike()
    {
        var before = service.Find(workspace.Id)!;
        desktop.Close(chrome);
        desktop.Minimize(code);
        desktop.Log.Clear();
        var renamed = Edit(name: "Abends")!;
        Assert.Equal((before.Id, before.Revision, "Abends"), (renamed.Id, renamed.Revision, renamed.Name));
        Assert.Equal(before.Windows, renamed.Windows);
        // Nothing is different, so nothing is saved.
        Assert.Same(renamed, Edit());
        var smaller = Edit(w => w.AppName == "Code" ? new(w) : null)!;
        Assert.Equal(before.Revision + 1, smaller.Revision);
        Assert.Equal(before.Windows.Single(w => w.AppName == "Code"), Assert.Single(smaller.Windows));
        Assert.Empty(desktop.Log);
        Assert.Null(Edit(_ => null));
        Assert.Null(Edit(name: " "));
    }

    [Fact]
    public void ATakenNameIsRefused()
    {
        service.Save("Musik", desktop.Monitors, Arrangement.Capture(desktop.Read()));
        Assert.Null(Edit(name: "musik"));
        Assert.Equal("LERNEN", Edit(name: "LERNEN")!.Name);
    }

    [Fact]
    public async Task ARunningSessionIsNotTouched()
    {
        desktop.Open("Spotify", "Spotify", new(100, 100, 500, 500));
        await Start();
        var (session, windows) = (service.Session, desktop.Read().Windows);
        Choose(Target(PageKind.Fixed));
        Assert.Same(session, service.Session);
        Assert.Equal(windows, desktop.Read().Windows);
        // Another page is no other arrangement.
        Assert.Empty(service.ReviewSession());
        Edit(w => w.AppName == "Code" ? new(w with { Frame = new(0, 0, 0.5, 1) }, HasNewPlace: true) : new(w), monitors: desktop.Monitors);
        Assert.Same(session, service.Session);
        Assert.Equal(windows, desktop.Read().Windows);
        Assert.True(service.CanRestore);
        var outcome = await service.Execute(new EndCommand(session!.Id, Restore: true));
        Assert.Equal(OutcomeKind.Done, outcome.Kind);
        Assert.Equal(WindowState.Normal, desktop.Read().Windows.Single(w => w.AppName == "Spotify").State);
    }

    [Fact]
    public void AnOldDraftDoesNotTakeBackWhatWasReadSince()
    {
        Choose(Target(PageKind.Course));
        var draft = service.Find(workspace.Id)!.Windows.Select(w => new DraftWindow(w)).ToList();
        service.Record(Page.Id, ReadingChange.Saved, Chapter4, "Teil 4", Spot);
        service.Edit(new(workspace.Id, "Neu", null, draft));
        Assert.Equal((Chapter4, Spot), (Page.Url, Page.Spot));
        Assert.Equal((Chapter4, "Neu"), (new CompanionService(desktop, folder.Store).Workspaces.Single().Windows.Single(w => w.AppName == "Google Chrome").Content!.Page!.Url, service.Find(workspace.Id)!.Name));
    }

    [Fact]
    public void ThereIsOneCourseInAWorkspace()
    {
        Assert.Null(Edit(w => new(w with { Content = new(Page: Target(PageKind.Course)) }, HasNewContent: true)));
        Assert.Null(service.Save("Zwei", desktop.Monitors, [.. workspace.Windows.Select(w => w with { AppId = "chrome.exe|", Content = new(Page: Target(PageKind.Course)) })]));
    }

    // MARK: Files from before

    [Fact]
    public async Task AWorkspaceWithAllItsTabsStaysAsItIs()
    {
        var file = Path.Combine(folder.Path, "workspaces.json");
        workspace = Edit(w => w.AppName == "Code" ? new(w) : new(w with { Content = new(Tabs: [Chapter3, "https://b.example/"], ActiveTab: 1) }, HasNewContent: true))!;
        // Exactly as version 13.2 wrote it.
        var json = JsonNode.Parse(File.ReadAllText(file))!;
        foreach (var saved in json["workspaces"]!.AsArray())
        {
            saved!.AsObject().Remove("isRenamed");
            foreach (var window in saved["windows"]!.AsArray()) (window!["content"] as JsonObject)?.Remove("page");
        }
        File.WriteAllText(file, json.ToJsonString());
        var later = new CompanionService(desktop, folder.Store) { Patience = service.Patience };
        var old = later.Workspaces.Single().Windows.Single(w => w.AppName == "Google Chrome").Content!;
        Assert.Equal([Chapter3, "https://b.example/"], old.Tabs);
        Assert.Equal((1, null), (old.ActiveTab, old.Page));
        // A new name leaves them alone, and a start still opens all of them.
        later.Edit(new(workspace.Id, "Umbenannt", null, [.. later.Workspaces.Single().Windows.Select(w => new DraftWindow(w))]));
        Assert.Equal(old.Tabs, later.Workspaces.Single().Windows.Single(w => w.AppName == "Google Chrome").Content!.Tabs);
        desktop.Close(chrome);
        desktop.Programs["Google Chrome"] = () => Chrome("Kurs", new(0, 0, 800, 800));
        await later.Execute(new StartCommand(workspace.Id, later.Workspaces.Single().Revision, null));
        Assert.Equal(old.Tabs, Assert.Single(desktop.Opened)!.Tabs);
        Assert.Empty(desktop.Pages);
    }

    // MARK: Starting with a page

    [Fact]
    public async Task ACourseAmongTwelveOthersIsFoundAndNeverOpenedTwice()
    {
        desktop.Tabs![chrome] = [.. Enumerable.Range(1, 12).Select(i => desktop.Tab($"https://seite{i}.example/", $"Seite {i}", i == 1)), desktop.Tab(Chapter3, "Teil 3")];
        Choose(Target(PageKind.Course));
        for (var i = 0; i < 3; i++) Assert.Equal(OutcomeKind.Done, (await Start()).Kind);
        Assert.Equal(13, desktop.Tabs[chrome].Count);
        Assert.Equal(Chapter3, desktop.Tabs[chrome].Single(t => t.IsActive).Url);
        // Gone from there: opened once.
        desktop.Tabs[chrome].RemoveAll(t => t.Url == Chapter3);
        for (var i = 0; i < 2; i++) await Start();
        Assert.Equal(13, desktop.Tabs[chrome].Count);
    }

    [Fact]
    public async Task WithoutAWordFromTheBrowserNothingIsClaimed()
    {
        Choose(Target(PageKind.Fixed));
        async Task<Problem> Problem()
        {
            var outcome = await Start();
            Assert.Equal((OutcomeKind.Partial, 2, 2), (outcome.Kind, outcome.Arranged, outcome.Total));
            return Assert.Single(outcome.Problems!).Problem;
        }
        desktop.Unclear.Add(chrome);
        Assert.Equal(Core.Problem.PageUnclear, await Problem());
        desktop.HasOldExtension = true;
        Assert.Equal(Core.Problem.PageWithOldExtension, await Problem());
        (desktop.HasOldExtension, desktop.Tabs) = (false, null);
        Assert.Equal(Core.Problem.PageWithoutExtension, await Problem());
        // "Nur Fenster" needs nobody.
        Edit(w => new(w with { Content = null }, HasNewContent: w.AppName != "Code"));
        Assert.Equal(OutcomeKind.Done, (await Start()).Kind);
    }

    [Fact]
    public async Task AfterTheBrowserWasRestartedTheWindowWithTheCourseIsTaken()
    {
        Choose(Target(PageKind.Course));
        desktop.Close(chrome);
        // The browser brings back two windows by itself. The title of the wrong one fits better.
        desktop.Programs["Google Chrome"] = () =>
        {
            var course = Chrome("Suche", new(300, 100, 900, 700));
            var other = Chrome("Kurs", new(100, 100, 900, 700));
            desktop.Tabs = new() { [other] = [desktop.Tab("https://x.example/", "Kurs", true)], [course] = [desktop.Tab(Chapter3, "Teil 3"), desktop.Tab("https://y.example/", "Suche", true)] };
        };
        Assert.Equal(OutcomeKind.Done, (await Start()).Kind);
        var shown = Assert.Single(desktop.Pages, p => p.What == "show").Window!;
        Assert.Equal("Suche - Google Chrome", desktop[shown].Title);
        Assert.Equal(3, desktop.Tabs!.Values.Sum(t => t.Count));
    }

    // MARK: Reading

    [Fact]
    public void OnlyTheLinkedCourseMovesOn()
    {
        Choose(Target(PageKind.Course));
        var revision = service.Find(workspace.Id)!.Revision;
        var id = Page.Id;
        service.Record(id, ReadingChange.Saved, Chapter3, "Teil 3", Spot);
        Assert.Equal(Spot, Page.Spot);
        // The same page read again keeps the spot.
        service.Record(id, ReadingChange.Learned, Chapter3 + "#unten", "Teil 3", null);
        Assert.Equal((Chapter3, Spot), (Page.Url, Page.Spot));
        // Another site, for example a login, is not the course.
        service.Record(id, ReadingChange.Learned, "https://login.example/teil-4", "Anmelden", null);
        service.Record(id, ReadingChange.Learned, "http://kurs.example/teil-4", "Teil 4", null);
        service.Record(id, ReadingChange.Saved, "javascript:alert(1)", "", null);
        Assert.Equal((Chapter3, Spot), (Page.Url, Page.Spot));
        service.Record(id, ReadingChange.Learned, Chapter4, "Teil 4", null);
        Assert.Equal((Chapter4, null, id), (Page.Url, Page.Spot, Page.Id));
        Assert.Equal(revision, service.Find(workspace.Id)!.Revision);
        Assert.Null(service.Record(Guid.NewGuid(), ReadingChange.Learned, Chapter3, "", null));
        // A fixed page stays, whoever says otherwise.
        Choose(Target(PageKind.Fixed));
        Assert.Null(service.Record(Page.Id, ReadingChange.Learned, Chapter4, "", null));
        Assert.Equal(Chapter3, Page.Url);
    }

    [Fact]
    public void TheExtensionIsAnsweredWithWhatIsSaved()
    {
        Choose(Target(PageKind.Course));
        var hello = ChromeLink.TakeIn(service, JsonNode.Parse("""{"type":"hello"}""")!);
        Assert.Equal(Chapter3, (string)hello["courses"]![0]!["url"]!);
        var record = JsonNode.Parse($$"""{"type":"record","target":"{{Page.Id}}","change":"saved","url":"{{Chapter4}}","title":"Teil 4","spot":{"y":812.5,"height":4000,"tag":"p","text":"Hallo","nth":2,"offset":-3.25} }""")!;
        var answer = ChromeLink.TakeIn(service, record);
        Assert.Equal(812.5, (double)answer["course"]!["spot"]!["y"]!);
        Assert.Equal(new ReadingSpot(812.5, 4000, "p", "Hallo", 2, -3.25), Page.Spot);
        Choose(Target(PageKind.Course));
        Assert.Null(ChromeLink.TakeIn(service, record)["course"]);
        Assert.NotNull(ChromeLink.TakeIn(service, JsonNode.Parse("""{"type":"delete"}""")!)["error"]);
    }

    [Fact]
    public void NothingOfThePagesIsInThePreview()
    {
        Choose(Target(PageKind.Course));
        service.Record(Page.Id, ReadingChange.Saved, Chapter3, "Geheimer Titel", Spot);
        var sent = PreviewFormat.Write(LayoutPreview.Of(workspace.Monitors, service.Find(workspace.Id)!.Windows)).ToJsonString();
        Assert.DoesNotContain("kurs.example", sent);
        Assert.DoesNotContain("Geheimer", sent);
        Assert.DoesNotContain("Listen", sent);
        Assert.DoesNotContain("1200", sent);
    }
}

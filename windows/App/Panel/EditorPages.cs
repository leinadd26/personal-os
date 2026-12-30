using System.Collections.ObjectModel;
using System.Diagnostics;
using System.IO;
using System.Windows.Input;

namespace PersonalOS.Companion.Panel;

/// <summary>The editor of a workspace: a new one from what is open now, or one that is there from what is saved.</summary>
public sealed class SavePage : Page
{
    private readonly Workspace? edited;
    private DesktopSnapshot desktop;
    /// <summary>What the places of the windows refer to.</summary>
    private IReadOnlyList<MonitorInfo> monitors;
    private Picture picture;
    private string name = "";
    private bool isRearranged, isAdding;

    /// <param name="edited">Null for a new workspace.</param>
    public SavePage(PanelModel panel, Workspace? edited = null) : base(panel)
    {
        this.edited = edited;
        desktop = panel.Service.ReadDesktop();
        monitors = edited?.Monitors ?? desktop.Monitors;
        picture = null!;
        Save = new Do(() => Store(null), () => CanSave);
        Replace = new Do(() => Store(Existing), () => CanReplace);
        Rearrange = new Do(TakeArrangement, () => !isRearranged && !panel.IsBusy);
        KeepArrangement = new Do(BringBackArrangement);
        Add = new Do(() => IsAdding = true);
        if (edited is null) FillFromDesktop();
        else
        {
            name = edited.Name;
            foreach (var window in edited.Windows) Rows.Add(new(this, window, isSaved: true, isIncluded: true));
            FillAddable();
            Draw();
        }
    }

    public ObservableCollection<Row> Rows { get; } = [];
    /// <summary>Open windows that don't belong to the edited workspace yet.</summary>
    public ObservableCollection<Row> Addable { get; } = [];
    public Picture Picture { get => picture; private set => Set(ref picture, value); }
    public ICommand Save { get; }
    public ICommand Replace { get; }
    public ICommand Rearrange { get; }
    public ICommand KeepArrangement { get; }
    public ICommand Add { get; }

    public bool IsEditing => edited is not null;
    public bool IsNew => edited is null;
    public string Title => IsEditing ? "Workspace bearbeiten" : "Anordnung speichern";
    public bool CanAdd => IsEditing && !IsAdding && Addable.Count > 0;
    public bool IsAdding { get => isAdding && Addable.Count > 0; private set { if (Set(ref isAdding, value)) Changed(nameof(CanAdd)); } }
    public bool CanRearrange => IsEditing && !isRearranged;
    /// <summary>The picture already shows the new places. Saved is nothing yet.</summary>
    public bool IsRearranged => isRearranged;

    public string Name
    {
        get => name;
        set
        {
            if (!Set(ref name, value)) return;
            Changed(nameof(SaveText), nameof(CanReplace), nameof(ReplaceText), nameof(ReplaceNote), nameof(HasReplaceNote));
            // Dictation and assistive tools set the text without a key being pressed.
            CommandManager.InvalidateRequerySuggested();
        }
    }

    public int MaxNameLength => Workspace.MaxNameLength;
    private Workspace? Existing => Panel.Service.Workspaces.FirstOrDefault(w => w.Id != edited?.Id && Workspace.SameName(w.Name, Name));
    private IEnumerable<Row> Chosen => Rows.Concat(Addable).Where(r => r.IsIncluded);
    private bool HasWindows => Chosen.Any();
    private bool HasChanges => edited is null || isRearranged || Name.Trim() != edited.Name || Rows.Any(r => !r.IsIncluded || r.Target.IsTouched) || Addable.Any(r => r.IsIncluded);
    private bool CanSave => HasWindows && Name.Trim() != "" && Existing is null && HasChanges;
    public bool IsEmpty => Rows.Count == 0;
    public bool CanReplace => IsNew && Existing is not null && HasWindows;
    public string ReplaceText => $"„{Existing?.Name}“ ersetzen";
    public string SaveText => IsEmpty ? "Keine Fenster sichtbar" : !HasWindows ? "Mindestens ein Fenster auswählen" : Existing is not null ? "Name bereits vergeben"
        : IsEditing ? "Änderungen speichern" : "Workspace speichern";
    /// <summary>Nobody should lose a course by saving an arrangement.</summary>
    public string? ReplaceNote => CanReplace && Inherit(Existing!).Lost is { Count: > 0 } lost
        ? $"{Texts.List(lost)} {(lost.Count == 1 ? "gehört" : "gehören")} danach nicht mehr dazu." : null;
    public bool HasReplaceNote => ReplaceNote is not null;

    /// <summary>
    /// Windows may have been moved while the panel was closed. What was excluded stays excluded. An edited workspace
    /// only gets new windows to choose from, its own stay as they are in the draft.
    /// </summary>
    public void UpdateWindows()
    {
        desktop = Panel.Service.ReadDesktop();
        if (IsNew) FillFromDesktop();
        else
        {
            FillAddable();
            Draw();
        }
    }

    private void FillFromDesktop()
    {
        var known = Rows.ToDictionary(r => r.Window.LastSeen!);
        Rows.Clear();
        monitors = desktop.Monitors;
        var order = monitors.Select(m => m.Id).ToList();
        foreach (var window in Arrangement.Capture(desktop).OrderBy(w => order.IndexOf(w.MonitorId)))
            Rows.Add(known.TryGetValue(window.LastSeen!, out var same) ? same.MovedTo(window with { Id = same.Window.Id }) : new(this, window, isSaved: false, isIncluded: true));
        Draw();
    }

    private void FillAddable()
    {
        var known = Addable.ToDictionary(r => r.Window.LastSeen!);
        var taken = Find().Values.ToHashSet();
        Addable.Clear();
        foreach (var window in Arrangement.Capture(desktop).Where(w => !taken.Contains(w.LastSeen!)))
            Addable.Add(known.TryGetValue(window.LastSeen!, out var same) ? same.MovedTo(window with { Id = same.Window.Id }) : new(this, window, isSaved: false, isIncluded: false));
        Changed(nameof(CanAdd), nameof(IsAdding));
    }

    /// <summary>Which open windows the saved ones are, as far as that is clear.</summary>
    private Dictionary<Guid, WindowKey> Find() =>
        Panel.Service.Check(edited!).Windows.Where(m => m.Kind == MatchKind.Found).ToDictionary(m => m.Saved.Id, m => m.Window!.Key);

    /// <summary>The open window behind a row, if there is one.</summary>
    internal WindowKey? OpenWindow(Row row) => row.IsSaved ? Find().GetValueOrDefault(row.Window.Id) : row.Window.LastSeen;

    // MARK: Places

    /// <summary>Shows the present places in the picture. Windows that are closed or minimized keep theirs.</summary>
    private void TakeArrangement()
    {
        desktop = Panel.Service.ReadDesktop();
        FillAddable();
        var there = Arrangement.Capture(desktop).ToDictionary(w => w.LastSeen!);
        var open = Find();
        foreach (var row in Rows)
            if (open.GetValueOrDefault(row.Window.Id) is { } key && there.GetValueOrDefault(key) is { } now)
                row.Place = row.Window with { MonitorId = now.MonitorId, Frame = now.Frame, IsMaximized = now.IsMaximized, LastSeen = key };
        isRearranged = true;
        Draw();
        Changed(nameof(CanRearrange), nameof(IsRearranged));
    }

    private void BringBackArrangement()
    {
        foreach (var row in Rows) row.Place = null;
        isRearranged = false;
        Draw();
        Changed(nameof(CanRearrange), nameof(IsRearranged));
    }

    private (IReadOnlyList<MonitorInfo> Monitors, IReadOnlyList<DraftWindow> Windows) Draft()
    {
        var order = desktop.Windows.Select(w => w.Key).ToList();
        if (IsNew) return (monitors, [.. Rows.Where(r => r.IsIncluded).Select(r => new DraftWindow(r.Content(null))).OrderBy(d => order.IndexOf(d.Window.LastSeen!))]);

        // Whatever keeps its place stays on its monitor. New places refer to the monitors of now, which may have new names.
        var names = Monitors.Match(edited!.Monitors, desktop.Monitors).ToDictionary(m => m.Value.Id, m => m.Key);
        List<MonitorInfo> all = [.. edited.Monitors];
        SavedWindow On(SavedWindow window)
        {
            if (names.TryGetValue(window.MonitorId, out var known)) return window with { MonitorId = known };
            if (all.All(m => m.Id != window.MonitorId)) all.Add(desktop.Monitors.First(m => m.Id == window.MonitorId));
            return window;
        }
        var latest = Panel.Service.Find(edited.Id)?.Windows ?? edited.Windows;
        var own = Rows.Where(r => r.IsIncluded).Select(r =>
        {
            var page = latest.FirstOrDefault(w => w.Id == r.Window.Id)?.Content?.Page;
            var content = r.Content(page).Content;
            // The same course chosen again only gets a new tab.
            return new DraftWindow((r.Place is { } place ? On(place) : r.Window) with { Content = content }, r.Place is not null, r.Target.IsTouched && (content?.Page is null || content.Page.Id != page?.Id));
        }).ToList();
        // The present order, if it was asked for. New ones stand in front, or they might never be seen.
        var added = Addable.Where(r => r.IsIncluded).Select(r => new DraftWindow(On(r.Content(null)))).ToList();
        return (all, isRearranged
            ? [.. own.Where(d => d.HasNewPlace).Concat(added).OrderBy(d => order.IndexOf(d.Window.LastSeen!)), .. own.Where(d => !d.HasNewPlace)]
            : [.. added, .. own]);
    }

    internal void OpenTabs(Row row, PageKind kind) => Panel.Show(new TabPage(Panel, this, row, kind));

    internal void Draw()
    {
        var (all, windows) = Draft();
        Picture = Picture.Of(all, windows.Select(d => d.Window));
        Changed(nameof(SaveText), nameof(IsEmpty), nameof(CanReplace), nameof(ReplaceNote), nameof(HasReplaceNote));
        foreach (var row in Rows.Concat(Addable)) row.Target.Update();
        CommandManager.InvalidateRequerySuggested();
    }

    // MARK: Saving

    /// <summary>Pages and tabs of the workspace that is about to be replaced move over to the same windows.</summary>
    private (IReadOnlyDictionary<Guid, WindowContent> Contents, IReadOnlyList<string> Lost) Inherit(Workspace old)
    {
        var rows = Rows.Where(r => r.IsIncluded && r.Target.IsPossible).ToList();
        var open = Panel.Service.Check(old).Windows.Where(m => m.Kind == MatchKind.Found).ToDictionary(m => m.Saved.Id, m => m.Window!.Key);
        var hasCourse = rows.Any(r => r.Target.Page?.Kind == PageKind.Course);
        var contents = new Dictionary<Guid, WindowContent>();
        List<string> lost = [];
        var saved = old.Windows.Where(w => w.Content is { Page: not null } or { Tabs: not null }).ToList();
        foreach (var window in saved)
        {
            var row = open.TryGetValue(window.Id, out var key) ? rows.FirstOrDefault(r => r.Window.LastSeen == key) : rows.Count == 1 && saved.Count == 1 ? rows[0] : null;
            // Chosen anew is chosen.
            if (row?.Target.IsTouched == true) continue;
            if (row is null || window.Content!.Page?.Kind == PageKind.Course && hasCourse) lost.Add(window.Content!.Page is { } page ? $"„{page.Title}“" : $"{window.Content.Tabs!.Count} Tabs");
            else contents[row.Window.Id] = window.Content;
        }
        return (contents, lost);
    }

    private void Store(Workspace? replaced)
    {
        var course = Chosen.FirstOrDefault(r => r.Target.IsTouched && r.Target.Page?.Kind == PageKind.Course);
        var (all, windows) = Draft();
        Workspace? saved;
        if (edited is null)
        {
            var inherited = replaced is null ? null : Inherit(replaced).Contents;
            saved = Panel.Service.Save(Name, all, [.. windows.Select(d => inherited?.GetValueOrDefault(d.Window.Id) is { } content ? d.Window with { Content = content } : d.Window)], replaced?.Id);
        }
        else saved = Panel.Service.Edit(new(edited.Id, Name.Trim() == edited.Name ? null : Name, isRearranged || all.Count != edited.Monitors.Count ? all : null, windows));
        if (saved is null)
        {
            // Deleted in the meantime, for example. Otherwise the button says what is wrong.
            if (edited is not null && Panel.Service.Find(edited.Id) is null) Panel.ShowHome(new("Diesen Workspace gibt es nicht mehr.", true));
            else Draw();
            return;
        }
        Panel.Choose(saved);
        var notice = edited is null ? Notice.AfterSave(saved) : new Notice(Panel.Service.Session?.WorkspaceId == saved.Id ? "Gespeichert. Gilt, sobald du den Workspace wieder anwendest." : "Änderungen gespeichert.");
        ((HomePage)Panel.Page).Update(notice);
        if (course is not null && saved.Windows.Select(w => w.Content?.Page).FirstOrDefault(p => p?.Kind == PageKind.Course) is { } page) _ = Connect(page, course.Target.Tab, notice);
    }

    private async Task Connect(PageTarget page, TabChoice? tab, Notice notice)
    {
        var result = await Task.Run(() => Panel.Service.Link(page, tab));
        if (Panel.Page is HomePage home && home.Notice == notice) home.Update(Notice.AfterLink(notice, page, result));
    }

    public sealed class Row : Observable
    {
        private readonly SavePage page;
        private bool isIncluded;

        public Row(SavePage page, SavedWindow window, bool isSaved, bool isIncluded)
        {
            (this.page, Window, IsSaved, this.isIncluded) = (page, window, isSaved, isIncluded);
            Target = new(page, this);
        }

        public SavedWindow Window { get; private set; }
        public bool IsSaved { get; }
        /// <summary>The place taken over from the desktop, as long as it isn't saved.</summary>
        internal SavedWindow? Place { get; set; }
        public BrowserTarget Target { get; }
        public string AppName => Window.AppName;
        public string AppPath => Window.AppPath;
        public string Detail
        {
            get
            {
                var all = IsSaved ? page.edited!.Monitors : page.desktop.Monitors;
                var monitor = all.FirstOrDefault(m => m.Id == Window.MonitorId) is { } known ? Monitors.Name(known, all) : "";
                return Window.Label == "" ? monitor : monitor == "" ? Window.Label : $"{monitor} · {Window.Label}";
            }
        }
        public bool IsIncluded { get => isIncluded; set { if (Set(ref isIncluded, value)) page.Draw(); } }

        internal Row MovedTo(SavedWindow window)
        {
            Window = window;
            Changed(nameof(Detail), nameof(AppName));
            return this;
        }

        /// <param name="latest">The page as it is saved now. If the same one was chosen again, everything read since counts.</param>
        internal SavedWindow Content(PageTarget? latest)
        {
            if (!Target.IsTouched) return Window;
            if (Target.Page is { Kind: PageKind.Course } chosen && latest?.Kind == PageKind.Course && PageAddress.IsSame(chosen.Url, latest.Url)) Target.Continue(latest);
            return Window with { Content = Target.Page is { } page ? new(Page: page) : null };
        }
    }
}

/// <summary>What a browser window of a workspace brings along: nothing, a fixed page or a course.</summary>
public sealed class BrowserTarget : Observable
{
    private readonly SavePage page;
    private readonly SavePage.Row row;
    private readonly WindowContent? saved;

    public BrowserTarget(SavePage page, SavePage.Row row)
    {
        (this.page, this.row) = (page, row);
        saved = row.Window.Content;
        Page = saved?.Page;
        IsPossible = Browser.HasTabs(row.Window.AppId);
        Options = [new(this, null, "Nur Fenster"), new(this, PageKind.Fixed, "Feste Seite"), new(this, PageKind.Course, "Lernfortschritt")];
        TakeBack = new Do(() => Set(saved?.Page, null, isTouched: false));
    }

    public bool IsPossible { get; }
    /// <summary>Only what was touched is saved.</summary>
    public bool IsTouched { get; private set; }
    public PageTarget? Page { get; private set; }
    public TabChoice? Tab { get; private set; }
    public IReadOnlyList<Option> Options { get; }
    public ICommand TakeBack { get; }

    public bool IsVisible => IsPossible && row.IsIncluded;
    private int OldTabs => saved?.Tabs?.Count ?? 0;
    public string? Text => Page is { } page ? $"{page.Title} · {PageAddress.Domain(page.Url)}{(page.Spot is null ? "" : " · mit Stelle")}"
        : OldTabs == 0 ? null
        : IsTouched ? $"Ersetzt beim Speichern {OldTabsText}." : $"Bisher: {OldTabsText}. {(OldTabs == 1 ? "Er bleibt" : "Sie bleiben")}, bis du etwas anderes wählst.";
    public bool HasText => Text is not null;
    /// <summary>Said on top of the new page: the old tabs are gone afterwards.</summary>
    public string? Warning => IsTouched && Page is not null && OldTabs > 0 ? $"Ersetzt beim Speichern {OldTabsText}." : null;
    public bool HasWarning => Warning is not null;
    public bool CanTakeBack => IsTouched && saved is not null;
    private string OldTabsText => OldTabs == 1 ? "1 Tab" : $"{OldTabs} Tabs";

    private bool IsCourseElsewhere => page.Rows.Concat(page.Addable).Any(r => r != row && r.IsIncluded && r.Target.Page?.Kind == PageKind.Course);

    private void Choose(PageKind? kind)
    {
        if (kind is { } wanted) page.OpenTabs(row, wanted);
        else Set(null, null);
    }

    internal void Choose(PageKind kind, BrowserTab tab, string link) =>
        Set(new(Guid.NewGuid(), kind, tab.Url, tab.Title == "" ? PageAddress.Domain(tab.Url) : tab.Title), new(link, tab.Id));

    internal void Continue(PageTarget latest) => Page = latest;

    private void Set(PageTarget? next, TabChoice? tab, bool isTouched = true)
    {
        (Page, Tab) = (next, tab);
        // Back to what it was is no change.
        IsTouched = isTouched && !(next is null && saved is null);
        page.Draw();
    }

    public void Update()
    {
        Changed(nameof(IsVisible), nameof(Text), nameof(HasText), nameof(Warning), nameof(HasWarning), nameof(CanTakeBack));
        foreach (var option in Options) option.Update();
    }

    public sealed class Option(BrowserTarget target, PageKind? kind, string text) : Observable
    {
        public string Text => text;
        public bool IsSelected => target.Page?.Kind == kind && (kind is not null || target.IsTouched || target.OldTabs == 0);
        public bool IsAllowed => kind != PageKind.Course || !target.IsCourseElsewhere;
        public string? Hint => IsAllowed ? null : "Es gibt schon ein Lernziel in diesem Workspace.";
        public string SpokenName => IsSelected ? $"{text}, ausgewählt" : text;
        public ICommand Choose { get; } = new Do(() => target.Choose(kind), () => kind != PageKind.Course || !target.IsCourseElsewhere);
        public void Update() => Changed(nameof(IsSelected), nameof(IsAllowed), nameof(Hint), nameof(SpokenName));
    }
}

/// <summary>Chooses one of the tabs that are open in Chrome.</summary>
public sealed class TabPage : Page
{
    private const int ManyTabs = 7;
    private readonly SavePage editor;
    private readonly SavePage.Row row;
    private readonly PageKind kind;
    private BrowserSnapshot? browser;
    private BrowserWindow? window;
    private string search = "";
    private bool isLoading = true;

    public TabPage(PanelModel panel, SavePage editor, SavePage.Row row, PageKind kind) : base(panel)
    {
        (this.editor, this.row, this.kind) = (editor, row, kind);
        Again = new Do(() => _ = Load(), () => !IsLoading);
        ShowFolder = new Do(() => Process.Start(new ProcessStartInfo("explorer.exe", [Folder]))?.Dispose());
        OtherWindow = new Do(() => Pick(null));
        Loaded = Load();
    }

    /// <summary>The extension lies beside the program.</summary>
    private static string Folder => Path.Combine(Path.GetDirectoryName(Environment.ProcessPath)!, "Chrome-Erweiterung");

    public override Page? Parent => editor;
    public Task Loaded { get; }
    public string Title => kind == PageKind.Course ? "Kurs auswählen" : "Seite auswählen";
    public string Text => kind == PageKind.Course ? "Hier geht es beim nächsten Start weiter. Das Lesezeichen folgt dir nur in diesem Tab." : "Diese Seite öffnet sich bei jedem Start.";
    public ObservableCollection<Tab> Tabs { get; } = [];
    public ObservableCollection<Choice> Windows { get; } = [];
    public ICommand Again { get; }
    public ICommand ShowFolder { get; }
    public ICommand OtherWindow { get; }

    public bool IsLoading { get => isLoading; private set => Set(ref isLoading, value); }
    public string? Problem { get; private set; }
    public IReadOnlyList<string> Steps { get; private set; } = [];
    public bool HasProblem => Problem is not null;
    public bool CanShowFolder => Steps.Count > 0 && Directory.Exists(Folder);
    public bool IsChoosingWindow => !HasProblem && !IsLoading && window is null;
    public bool IsChoosingTab => !HasProblem && !IsLoading && window is not null;
    public bool HasOtherWindows => IsChoosingTab && Windows.Count > 1;
    public bool CanSearch => IsChoosingTab && window!.Tabs.Count(IsPossible) > ManyTabs;
    public string? Empty => !IsChoosingTab || Tabs.Count > 0 ? null : Search.Trim() == "" ? "In diesem Fenster ist keine Website geöffnet." : "Kein Tab passt dazu.";
    public bool IsEmpty => Empty is not null;

    public string Search { get => search; set { if (Set(ref search, value)) Fill(); } }

    public async Task Load()
    {
        IsLoading = true;
        var service = Panel.Service;
        browser = await Task.Run(service.ReadBrowser);
        IsLoading = false;
        var isOpen = service.ReadDesktop().Windows.Any(w => Browser.HasTabs(w.AppId));
        (Problem, Steps) = browser switch
        {
            null when !isOpen => ("Chrome ist gerade nicht geöffnet. Öffne die Seite dort und komm hierher zurück.", []),
            null => ("Chrome braucht dafür einmal die Erweiterung von Personal OS.",
                ["1. Öffne in Chrome chrome://extensions.", "2. Schalte oben rechts den Entwicklermodus ein.", "3. Klick auf „Entpackte Erweiterung laden“ und wähle den Ordner „Chrome-Erweiterung“."]),
            { IsOutdated: true } => ("Die Erweiterung in Chrome ist noch die alte.", ["1. Öffne in Chrome chrome://extensions.", "2. Klick bei Personal OS auf den runden Pfeil „Neu laden“."]),
            { Windows.Count: 0 } => ("Chrome zeigt gerade kein normales Fenster. Inkognito-Fenster bleiben außen vor.", []),
            _ => ((string?)null, (IReadOnlyList<string>)[]),
        };
        Windows.Clear();
        foreach (var found in browser?.Windows ?? []) Windows.Add(new(this, found));
        // Only if it is certain. Otherwise it is asked.
        var key = editor.OpenWindow(row);
        Pick(HasProblem ? null : window is { } before && browser!.Windows.FirstOrDefault(w => w.Link == before.Link && w.Id == before.Id) is { } same ? same
            : key is not null && browser!.Find(key) is { } own ? own
            : browser!.Windows is [var only] ? only : null);
    }

    private static bool IsPossible(BrowserTab tab) => PageAddress.IsWebsite(tab.Url);

    private void Pick(BrowserWindow? next)
    {
        window = next;
        Fill();
    }

    private void Fill()
    {
        Tabs.Clear();
        var words = CanSearch ? Search.Split(' ', StringSplitOptions.RemoveEmptyEntries) : [];
        // The one in view first, it is the most likely.
        foreach (var tab in (window?.Tabs ?? []).Where(IsPossible).OrderByDescending(t => t.IsActive))
            if (words.All(w => $"{tab.Title} {PageAddress.Domain(tab.Url)}".Contains(w, StringComparison.CurrentCultureIgnoreCase))) Tabs.Add(new(this, tab));
        Changed(nameof(Problem), nameof(HasProblem), nameof(Steps), nameof(CanShowFolder), nameof(IsChoosingWindow), nameof(IsChoosingTab), nameof(HasOtherWindows), nameof(CanSearch), nameof(Empty), nameof(IsEmpty));
        CommandManager.InvalidateRequerySuggested();
    }

    private void Take(BrowserTab tab)
    {
        row.Target.Choose(kind, tab, window!.Link);
        Panel.Show(editor, -1);
    }

    public sealed class Tab(TabPage page, BrowserTab tab)
    {
        public string Title => tab.Title == "" ? Domain : tab.Title;
        public string Domain => PageAddress.Domain(tab.Url);
        public bool IsInFront => tab.IsActive;
        public string SpokenName => $"{Title}, {Domain}{(IsInFront ? ", gerade sichtbar" : "")}";
        public ICommand Choose { get; } = new Do(() => page.Take(tab));
    }

    public sealed class Choice(TabPage page, BrowserWindow window)
    {
        public string Title => window.Tabs.FirstOrDefault(t => t.IsActive)?.Title is { Length: > 0 } title ? title : "Chrome-Fenster";
        public string Detail => $"{(window.Tabs.Count == 1 ? "1 Tab" : $"{window.Tabs.Count} Tabs")}{(window.State == WindowState.Minimized ? " · minimiert" : "")}";
        public ICommand Choose { get; } = new Do(() => page.Pick(window));
    }
}

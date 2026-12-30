using System.Collections.ObjectModel;
using System.Windows.Input;

namespace PersonalOS.Companion.Panel;

/// <summary>A picture of windows on monitors. Windows with the same ID move to their new place.</summary>
/// <param name="Apps">The program behind each window, for its symbol.</param>
public sealed record Picture(LayoutPreview Layout, IReadOnlyDictionary<Guid, string> Apps, bool IsLit = false)
{
    public static Picture Of(IReadOnlyList<MonitorInfo> monitors, IEnumerable<SavedWindow> windows, bool isLit = false)
    {
        var all = windows.ToList();
        return new(LayoutPreview.Of(monitors, all), all.ToDictionary(w => w.Id, w => w.AppPath), isLit);
    }

    /// <summary>A workspace as it would stand on the monitors that are connected now.</summary>
    public static Picture Of(Workspace workspace, IReadOnlyList<MonitorInfo> current, bool isLit = false)
    {
        var map = Monitors.Match(workspace.Monitors, current);
        // Without one of its monitors it is shown as saved. Once started, its windows are on the main one.
        return isLit || workspace.Monitors.All(m => map.ContainsKey(m.Id))
            ? Of(current, workspace.Windows.Select(w => w with { MonitorId = (map.GetValueOrDefault(w.MonitorId) ?? Monitors.Primary(current)).Id }), isLit)
            : Of(workspace.Monitors, workspace.Windows);
    }
}

public sealed class HomePage : Page
{
    private Notice? notice;
    private Picture picture;
    private bool isArranging, isOpening;
    private IReadOnlyList<WindowDrift> drifts;

    public HomePage(PanelModel panel, Notice? notice = null) : base(panel)
    {
        this.notice = notice;
        drifts = panel.Service.ReviewSession();
        picture = Resting();
        Save = new Do(() => panel.Show(new SavePage(panel)), () => !panel.IsBusy);
        ShowList = new Do(() => panel.Show(new ListPage(panel)), () => !panel.IsBusy);
        Start = new Do(() => _ = panel.Start(), () => !panel.IsBusy);
        End = new Do(() => panel.Show(new EndPage(panel)), () => !panel.IsBusy);
    }

    public ICommand Save { get; }
    public ICommand ShowList { get; }
    public ICommand Start { get; }
    public ICommand End { get; }

    private Workspace? Chosen => Panel.Chosen;
    public bool IsEmpty => Chosen is null;
    public bool HasWorkspace => Chosen is not null;
    public bool IsActive => Chosen is { } chosen && Panel.Service.Session?.WorkspaceId == chosen.Id;
    /// <summary>The session went on after a restart, but the windows did not stay as they were.</summary>
    public bool IsChanged => IsActive && drifts.Count > 0;
    public IReadOnlyList<string> Changes => IsChanged ? Texts.Describe(drifts) : [];
    public bool CanStart => HasWorkspace && (!IsActive || IsChanged);
    public string Name => Chosen?.Name ?? "Dein Desktop";
    public string Tag => IsChanged ? "Anordnung geändert" : IsActive ? "Workspace aktiv" : IsEmpty ? "Gerade geöffnet" : "Workspace";
    public string StartText => isOpening ? "Programme werden geöffnet …" : isArranging ? "Wird angeordnet …" : IsChanged ? "Erneut anwenden" : Panel.Service.Session is null ? "Workspace starten" : "Hierher wechseln";
    public Notice? Notice { get => notice; private set { if (Set(ref notice, value)) Changed(nameof(HasNotice)); } }
    public bool HasNotice => Notice is not null;
    public Picture Picture { get => picture; private set => Set(ref picture, value); }

    public void Update(Notice? notice = null)
    {
        isArranging = isOpening = false;
        Notice = notice;
        drifts = Panel.Service.ReviewSession();
        Picture = Resting();
        Changed(nameof(IsChanged), nameof(Changes), nameof(IsEmpty), nameof(HasWorkspace), nameof(IsActive), nameof(CanStart), nameof(Name), nameof(Tag), nameof(StartText));
    }

    /// <summary>The windows leave their present places and fly to those of the workspace, together with the real ones.</summary>
    public async Task ShowFlight(StartCheck check)
    {
        var ids = check.Windows.Where(w => w.Window is not null).ToDictionary(w => w.Window!.Key, w => w.Saved.Id);
        var now = Arrangement.Capture(check.Desktop).Select(w => ids.TryGetValue(w.LastSeen!, out var id) ? w with { Id = id } : w);
        isArranging = true;
        isOpening = check.OpensPrograms;
        Changed(nameof(StartText));
        Notice = null;
        Picture = Picture.Of(check.Desktop.Monitors, now);
        await Task.Delay(Motion.Time(230));
        Picture = Picture.Of(check.Workspace, check.Desktop.Monitors, isLit: true);
        await Task.Delay(Motion.Time(480));
    }

    private Picture Resting()
    {
        var desktop = Panel.Service.ReadDesktop();
        return Chosen is { } workspace ? Picture.Of(workspace, desktop.Monitors, IsActive && !IsChanged) : Picture.Of(desktop.Monitors, Arrangement.Capture(desktop));
    }
}

public sealed class ListPage : Page
{
    public ListPage(PanelModel panel) : base(panel) => Fill();

    public ObservableCollection<Row> Rows { get; } = [];

    private void Fill()
    {
        Rows.Clear();
        foreach (var workspace in Panel.Service.Workspaces) Rows.Add(new(this, workspace));
    }

    public sealed class Row : Observable
    {
        private bool isAsking;

        public Row(ListPage list, Workspace workspace)
        {
            var panel = list.Panel;
            Name = workspace.Name;
            Detail = Texts.List(workspace.Windows.Select(w => w.AppName));
            IsActive = panel.Service.Session?.WorkspaceId == workspace.Id;
            IsChosen = panel.Chosen?.Id == workspace.Id;
            Choose = new Do(() => panel.Choose(workspace));
            Ask = new Do(() => IsAsking = true);
            Keep = new Do(() => IsAsking = false);
            Delete = new Do(() =>
            {
                panel.Service.Delete(workspace.Id);
                list.Rows.Remove(this);
                if (list.Rows.Count == 0) panel.ShowHome();
            });
        }

        public string Name { get; }
        public string Detail { get; }
        public bool IsActive { get; }
        public bool IsChosen { get; }
        public bool CanDelete => !IsActive;
        public bool IsAsking { get => isAsking; private set => Set(ref isAsking, value); }
        public ICommand Choose { get; }
        public ICommand Ask { get; }
        public ICommand Keep { get; }
        public ICommand Delete { get; }
        public string ChooseName => $"{Name} auswählen";
        public string DeleteName => $"{Name} löschen";
    }
}

public sealed class SavePage : Page
{
    private DesktopSnapshot desktop;
    private Picture picture;
    private string name = "";

    public SavePage(PanelModel panel) : base(panel)
    {
        desktop = panel.Service.ReadDesktop();
        picture = null!;
        Fill([]);
        Save = new Do(() => Store(null), () => CanSave);
        Replace = new Do(() => Store(Existing), () => Existing is not null && HasWindows);
    }

    public ObservableCollection<Row> Rows { get; } = [];
    public Picture Picture { get => picture; private set => Set(ref picture, value); }
    public ICommand Save { get; }
    public ICommand Replace { get; }

    public string Name
    {
        get => name;
        set
        {
            if (!Set(ref name, value)) return;
            Changed(nameof(SaveText), nameof(CanReplace), nameof(ReplaceText));
            // Dictation and assistive tools set the text without a key being pressed.
            CommandManager.InvalidateRequerySuggested();
        }
    }

    public int MaxNameLength => Workspace.MaxNameLength;
    private Workspace? Existing => Panel.Service.Workspaces.FirstOrDefault(w => Workspace.SameName(w.Name, Name));
    private bool HasWindows => Rows.Any(r => r.IsIncluded);
    private bool CanSave => HasWindows && Name.Trim() != "" && Existing is null;
    public bool IsEmpty => Rows.Count == 0;
    public bool CanReplace => Existing is not null && HasWindows;
    public string ReplaceText => $"„{Existing?.Name}“ ersetzen";
    public string SaveText => IsEmpty ? "Keine Fenster sichtbar" : !HasWindows ? "Mindestens ein Fenster auswählen" : Existing is not null ? "Name bereits vergeben" : "Workspace speichern";

    /// <summary>Windows may have been moved while the panel was closed. What was excluded stays excluded.</summary>
    public void UpdateWindows()
    {
        desktop = Panel.Service.ReadDesktop();
        Fill([.. Rows.Where(r => !r.IsIncluded).Select(r => r.Window.LastSeen)]);
    }

    private void Fill(HashSet<WindowKey?> excluded)
    {
        var known = Rows.ToDictionary(r => r.Window.LastSeen!, r => r.Window.Id);
        Rows.Clear();
        var order = desktop.Monitors.Select(m => m.Id).ToList();
        foreach (var window in Arrangement.Capture(desktop).OrderBy(w => order.IndexOf(w.MonitorId)))
        {
            var same = known.TryGetValue(window.LastSeen!, out var id) ? window with { Id = id } : window;
            Rows.Add(new(this, same, Monitors.Name(desktop.Monitors.First(m => m.Id == window.MonitorId), desktop.Monitors), !excluded.Contains(window.LastSeen)));
        }
        Draw();
    }

    private void Draw()
    {
        Picture = Picture.Of(desktop.Monitors, Included());
        Changed(nameof(SaveText), nameof(IsEmpty), nameof(CanReplace));
        CommandManager.InvalidateRequerySuggested();
    }

    /// <summary>In the order of the desktop, front to back, not in that of the list.</summary>
    private IReadOnlyList<SavedWindow> Included()
    {
        var order = desktop.Windows.Select(w => w.Key).ToList();
        return [.. Rows.Where(r => r.IsIncluded).Select(r => r.Window).OrderBy(w => order.IndexOf(w.LastSeen!))];
    }

    private void Store(Workspace? replaced)
    {
        if (Panel.Service.Save(Name, desktop.Monitors, Included(), replaced?.Id) is not { } saved) return;
        Panel.Choose(saved);
        ((HomePage)Panel.Page).Update(new($"Gespeichert mit {WindowsText(saved.Windows.Count)}."));
    }

    private static string WindowsText(int count) => Texts.WindowsDative(count);

    public sealed class Row(SavePage page, SavedWindow window, string monitor, bool isIncluded) : Observable
    {
        private bool isIncluded = isIncluded;

        public SavedWindow Window => window;
        public string AppName => window.AppName;
        public string AppPath => window.AppPath;
        public string Detail => window.Label == "" ? monitor : $"{monitor} · {window.Label}";
        public bool IsIncluded { get => isIncluded; set { if (Set(ref isIncluded, value)) page.Draw(); } }
    }
}

/// <summary>Whatever has to be settled before a start: unclear or missing windows and monitors.</summary>
public sealed class StartPage : Page
{
    private readonly Workspace workspace;
    private readonly Dictionary<Guid, WindowKey> chosen = [];
    private StartCheck check;

    public StartPage(PanelModel panel, Workspace workspace, StartCheck check) : base(panel)
    {
        this.workspace = workspace;
        this.check = check;
        Fill();
        Again = new Do(CheckAgain, () => !panel.IsBusy);
        Start = new Do(() => _ = panel.Start(new(workspace.Id, workspace.Revision, panel.Service.Session?.Id, AllChosen(), AllowMissing: true, AllowOtherMonitor: true)),
            () => !panel.IsBusy && CanStart);
    }

    public string Title => workspace.Name;
    public ICommand Again { get; }
    public ICommand Start { get; }
    public ObservableCollection<Question> Questions { get; } = [];
    public string? MonitorText { get; private set; }
    public bool HasMonitorText => MonitorText is not null;
    private bool CanStart => Questions.Count < workspace.Windows.Count || Questions.Any(q => q.Selected is not null || q.WillOpen);

    public string StartText => !CanStart ? "Kein Fenster geöffnet"
        : Questions.Any(q => q.Selected is null && !q.WillOpen) ? "Ohne fehlende Fenster starten"
        : "Workspace starten";

    public void CheckAgain()
    {
        check = Panel.Service.Check(workspace, chosen);
        // Everything has been settled in the meantime.
        if (check.Obstacle is null && chosen.Count == 0) Panel.ShowHome();
        else Fill();
    }

    private Dictionary<Guid, WindowKey> AllChosen() =>
        Questions.Where(q => q.Selected is not null).ToDictionary(q => q.Saved.Id, q => q.Selected!.Key);

    private void Fill()
    {
        var missing = check.MissingMonitors;
        var windows = workspace.Windows.Count(w => missing.Any(m => m.Id == w.MonitorId));
        MonitorText = missing.Count == 0 ? null
            : $"{Texts.List(missing.Select(m => Monitors.Name(m, workspace.Monitors)))} {(missing.Count == 1 ? "ist" : "sind")} nicht angeschlossen. {Texts.Windows(windows)} {(windows == 1 ? "kommt" : "kommen")} beim Start auf den Hauptmonitor.";
        Questions.Clear();
        var settled = check.Windows.Where(w => w.Kind == MatchKind.Found && !chosen.ContainsKey(w.Saved.Id)).Select(w => w.Window!.Key).ToHashSet();
        var free = check.Desktop.Windows.Where(w => !settled.Contains(w.Key)).ToList();
        foreach (var match in check.Windows.Where(w => w.Kind != MatchKind.Found || chosen.ContainsKey(w.Saved.Id)))
            Questions.Add(new(this, match, free, check.Openable.Contains(match.Saved.Id)));
        Refresh();
    }

    /// <summary>One window cannot stand in two places.</summary>
    private void Picked(Question question)
    {
        if (question.Selected is { } window)
        {
            chosen[question.Saved.Id] = window.Key;
            foreach (var other in Questions.Where(q => q != question && q.Selected?.Key == window.Key)) other.Clear();
        }
        else chosen.Remove(question.Saved.Id);
        Refresh();
    }

    private void Refresh()
    {
        Changed(nameof(StartText), nameof(MonitorText), nameof(HasMonitorText));
        CommandManager.InvalidateRequerySuggested();
    }

    public sealed class Question : Observable
    {
        private readonly StartPage page;
        private readonly bool canOpen;
        private DesktopWindow? selected;
        private bool showsOthers;

        public Question(StartPage page, WindowMatch match, IReadOnlyList<DesktopWindow> free, bool canOpen)
        {
            this.canOpen = canOpen;
            this.page = page;
            Saved = match.Saved;
            selected = match.Window;
            var own = match.Kind == MatchKind.Found ? [match.Window!, .. match.Candidates] : match.Candidates;
            Options = [.. own.Select(w => new Option(this, w))];
            Others = [.. free.Where(w => own.All(o => o.Key != w.Key)).Select(w => new Option(this, w))];
            ShowOthers = new Do(() => ShowsOthers = true);
            showsOthers = selected is not null && own.All(o => o.Key != selected.Key);
        }

        public SavedWindow Saved { get; }
        public string AppName => Saved.AppName;
        public string AppPath => Saved.AppPath;
        public string Detail => Options.Count > 1 ? "Welches Fenster soll es sein?" : Options.Count == 1 ? "Dieses Fenster verwenden?" : WillOpen ? "Wird beim Start geöffnet" : "Ist gerade nicht geöffnet";
        /// <summary>Not open, but the start opens it.</summary>
        public bool WillOpen => canOpen && Selected is null;
        public string? Remembered => Saved.Label == "" ? null : $"Gespeichert als „{Saved.Label}“";
        public IReadOnlyList<Option> Options { get; }
        public IReadOnlyList<Option> Others { get; }
        public ICommand ShowOthers { get; }
        public bool ShowsOthers { get => showsOthers; private set { if (Set(ref showsOthers, value)) Changed(nameof(CanShowOthers)); } }
        public bool CanShowOthers => !ShowsOthers && Others.Count > 0;

        public DesktopWindow? Selected
        {
            get => selected;
            set
            {
                if (selected?.Key == value?.Key) return;
                selected = value;
                Update();
                page.Picked(this);
            }
        }

        public void Clear()
        {
            selected = null;
            page.chosen.Remove(Saved.Id);
            Update();
        }

        private void Update()
        {
            foreach (var option in Options.Concat(Others)) option.Update();
        }
    }

    public sealed class Option(Question question, DesktopWindow window) : Observable
    {
        public string Title => window.Label == "" ? window.AppName : window.Label;
        public string Detail => window.State == WindowState.Minimized ? $"{window.AppName} · minimiert" : window.AppName;
        public string AppPath => window.AppPath;

        /// <summary>A second click takes the choice back.</summary>
        public bool IsSelected
        {
            get => question.Selected?.Key == window.Key;
            set => question.Selected = value ? window : null;
        }

        public void Update() => Changed(nameof(IsSelected));
    }
}

/// <summary>Back to the desktop from before, or leave everything as it is.</summary>
public sealed class EndPage : Page
{
    public EndPage(PanelModel panel) : base(panel)
    {
        var session = panel.Service.Session;
        var now = panel.Service.ReadDesktop();
        Title = panel.Service.Active?.Name ?? "";
        var original = session?.Original ?? now;
        var there = original.Windows.Where(w => now.Find(w.Key) is not null).ToList();
        Picture = Picture.Of(original.Monitors, Arrangement.Capture(original with { Windows = there }));

        var back = there.Where(w => w.State != WindowState.Minimized && now.Find(w.Key)!.State == WindowState.Minimized).Select(w => w.AppName);
        var away = there.Where(w => w.State == WindowState.Minimized && now.Find(w.Key)!.State != WindowState.Minimized).Select(w => w.AppName).ToList();
        var added = now.Windows.Where(w => w.State != WindowState.Minimized && original.Find(w.Key) is null).Select(w => w.AppName).ToList();
        List<string> parts = [];
        if (Texts.List(back) is { Length: > 0 } returning) parts.Add($"{returning} {Verb(back, "kommt", "kommen")} zurück.");
        if (away.Count > 0) parts.Add($"{Texts.List(away)} {Verb(away, "wird", "werden")} wieder minimiert.");
        if (added.Count > 0) parts.Add($"Neu Geöffnetes ({Texts.List(added)}) bleibt offen und wird minimiert.");
        if (parts.Count == 0) parts.Add("Die Fenster kehren an ihre vorherigen Plätze zurück.");
        CanRestore = panel.Service.CanRestore;
        Text = CanRestore ? string.Join(" ", parts) : "Die Fenster von vorher gibt es seit dem Neustart nicht mehr. Beim Beenden bleibt alles, wo es ist.";
        Restore = new Do(() => _ = panel.End(restore: true), () => !panel.IsBusy);
        Keep = new Do(() => _ = panel.End(restore: false), () => !panel.IsBusy);
    }

    public string Title { get; }
    public Picture Picture { get; }
    public string Text { get; }
    public bool CanRestore { get; }
    public string KeepText => CanRestore ? "Anordnung beibehalten" : "Workspace beenden";
    public ICommand Restore { get; }
    public ICommand Keep { get; }

    private static string Verb(IEnumerable<string> names, string one, string many) => names.Distinct().Count() == 1 ? one : many;
}

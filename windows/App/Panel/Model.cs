using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Windows.Input;
using PersonalOS.Companion.Core.Cloud;

namespace PersonalOS.Companion.Panel;

public abstract class Observable : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    protected bool Set<T>(ref T field, T value, [CallerMemberName] string name = "")
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value;
        Changed(name);
        return true;
    }

    protected void Changed(params string[] names)
    {
        foreach (var name in names) PropertyChanged?.Invoke(this, new(name));
    }
}

public sealed class Do(Action action, Func<bool>? isAllowed = null) : ICommand
{
    public event EventHandler? CanExecuteChanged
    {
        add => CommandManager.RequerySuggested += value;
        remove => CommandManager.RequerySuggested -= value;
    }

    public bool CanExecute(object? parameter) => isAllowed?.Invoke() ?? true;
    public void Execute(object? parameter) => action();
}

/// <summary>What the panel shows and does. All desktop work happens in <see cref="CompanionService"/>.</summary>
public sealed class PanelModel : Observable
{
    private readonly CompanionService service;
    private Page page;
    private bool isBusy;
    private Guid? session;

    public PanelModel(CompanionService service, Connection? connection = null)
    {
        this.service = service;
        Connection = connection;
        session = service.Session?.Id;
        // Both report from wherever they are working at the moment.
        var here = SynchronizationContext.Current;
        void Here(Action action) { if (here is null) action(); else here.Post(_ => action(), null); }
        service.Changed += () => Here(FollowService);
        if (connection is not null)
        {
            Badge = new(connection);
            connection.Changed += () => Here(FollowConnection);
        }
        OpenConnection = new Do(() => ShowConnection(), () => !IsBusy);
        Chosen = service.Active ?? service.Workspaces.FirstOrDefault();
        page = new HomePage(this);
    }

    /// <summary>The window in front of a freshly started workspace. It gets the keyboard once the panel closes.</summary>
    public WindowKey? FrontWindow { get; private set; }

    public CompanionService Service => service;
    public Connection? Connection { get; }
    public ConnectionBadge? Badge { get; }
    public ICommand OpenConnection { get; }
    public Workspace? Chosen { get; private set; }
    public Page Page { get => page; private set => Set(ref page, value); }

    /// <summary>Whether the page comes from deeper inside, 1, or is on the way back, -1.</summary>
    public int Direction { get; private set; }

    public bool IsBusy
    {
        get => isBusy;
        private set { if (Set(ref isBusy, value)) CommandManager.InvalidateRequerySuggested(); }
    }

    /// <summary>Called whenever the panel opens: windows and monitors may have changed.</summary>
    public void Refresh()
    {
        if (IsBusy) return;
        FrontWindow = null;
        // A half-written name or choice survives closing the panel by accident.
        if (Page is HomePage or EndPage) ShowHome(direction: 0);
        else if (Page is SavePage save) save.UpdateWindows();
        else if (Page is TabPage tabs) _ = tabs.Load();
        else if (Page is StartPage start) start.CheckAgain();
        else if (Page is PcPage) ShowHome(direction: 0);
        FollowConnection();
    }

    /// <summary>A workspace was started or ended from outside, or renamed in the library.</summary>
    private void FollowService()
    {
        // An action of the panel shows its own result.
        if (IsBusy) return;
        var isOther = session != service.Session?.Id;
        session = service.Session?.Id;
        if (isOther && service.Active is { } active) Chosen = active;
        if (Page is HomePage home) ShowHome(isOther ? null : home.Notice);
        else if (Page is EndPage && isOther) ShowHome();
        else if (Page is PcPage pc) pc.Update();
    }

    private void FollowConnection()
    {
        Badge?.Update();
        if (Page is PcPage pc)
        {
            if (Connection!.Status is ConnectionStatus.Expired) ShowHome();
            else pc.Update();
        }
        // Answered by itself, for example because the entry is gone from the library.
        else if (Page is LinkPage link && !IsQuestion(link.Id)) ShowConnection();
    }

    private bool IsQuestion(Guid workspace) => Connection!.Sharings.Any(s => s.Workspace.Id == workspace && s.Kind == SharingKind.Question);

    /// <summary>The next step of connecting, or what is connected.</summary>
    public void ShowConnection()
    {
        if (Connection is not { } connection || IsBusy) return;
        if (connection.Status is ConnectionStatus.SignedOut or ConnectionStatus.Expired) Show(new SignInPage(this));
        else if (connection.Status == ConnectionStatus.NeedsPermission) Show(new AllowPage(this));
        else if (connection.Sharings.FirstOrDefault(s => s.Kind == SharingKind.Question) is { } question) Show(new LinkPage(this, question));
        else if (Page is not PcPage) Show(new PcPage(this));
    }

    public async Task WhileBusy(Func<Task> action)
    {
        IsBusy = true;
        try { await action(); }
        finally { IsBusy = false; }
    }

    public void ShowHome(Notice? notice = null, int direction = -1)
    {
        if (Chosen is null || service.Find(Chosen.Id) is not { } current) Chosen = service.Active ?? service.Workspaces.FirstOrDefault();
        else Chosen = current;
        // The same page stays, so that its preview can move instead of being replaced.
        if (Page is HomePage home) home.Update(notice);
        else Show(new HomePage(this, notice), direction);
    }

    public void Show(Page next, int direction = 1)
    {
        Direction = direction;
        Page = next;
    }

    public void Choose(Workspace workspace)
    {
        Chosen = workspace;
        ShowHome();
    }

    /// <returns>True if there was a page to go back to.</returns>
    public bool GoBack()
    {
        if (Page is HomePage) return false;
        if (IsBusy) return true;
        if (Page.Parent is { } parent) Show(parent, -1);
        else ShowHome();
        return true;
    }

    public async Task<Outcome> Run(Command command)
    {
        IsBusy = true;
        try
        {
            var outcome = await service.Execute(command);
            FrontWindow = outcome.IsCarriedOut && command is StartCommand ? service.Session?.Placed.FirstOrDefault() : null;
            session = service.Session?.Id;
            return outcome;
        }
        finally { IsBusy = false; }
    }

    /// <summary>Checks first. Only a clear case starts right away, everything else becomes a question.</summary>
    public async Task Start(StartCommand? decided = null)
    {
        if (IsBusy || Chosen is not { } workspace) return;
        var check = service.Check(workspace, decided?.Chosen);
        if (decided is null && check.Obstacle is not null)
        {
            Show(new StartPage(this, workspace, check));
            return;
        }
        ShowHome();
        var home = (HomePage)Page;
        var arrival = home.ShowFlight(check);
        var outcome = await Run(decided ?? new(workspace.Id, workspace.Revision, service.Session?.Id));
        await arrival;
        Chosen = service.Find(workspace.Id) ?? Chosen;
        if (outcome.Kind is OutcomeKind.NeedsChoice or OutcomeKind.WindowMissing or OutcomeKind.MonitorMissing && Chosen is { } still)
            Show(new StartPage(this, still, service.Check(still)));
        else ShowHome(Notice.AfterStart(outcome, () => _ = Undo()));
    }

    public async Task End(bool restore)
    {
        if (IsBusy) return;
        var outcome = await Run(new EndCommand(service.Session?.Id, restore));
        ShowHome(Notice.AfterEnd(outcome, restore));
    }

    private async Task Undo()
    {
        if (IsBusy) return;
        var outcome = await Run(new UndoStartCommand(service.Session?.Id));
        Chosen = service.Active ?? Chosen;
        ShowHome(Notice.AfterEnd(outcome, restored: true));
    }
}

public abstract class Page(PanelModel panel) : Observable
{
    protected PanelModel Panel { get; } = panel;
    /// <summary>Where the way back leads, if not to the first page.</summary>
    public virtual Page? Parent => null;
    public ICommand Back { get; } = new Do(() => panel.GoBack(), () => !panel.IsBusy);
}

/// <summary>What came of an action, in words.</summary>
public sealed record Notice(string Text, bool IsProblem = false, IReadOnlyList<string>? Details = null, string? ActionText = null, ICommand? Action = null)
{
    public static Notice AfterStart(Outcome outcome, Action undo) => outcome.Kind switch
    {
        OutcomeKind.Done => new($"{Texts.Windows(outcome.Arranged)} angeordnet.{(outcome.Minimized > 0 ? $" {Texts.Others(outcome.Minimized)} minimiert." : "")}"),
        OutcomeKind.Partial => new(outcome.Arranged == outcome.Total ? $"{Texts.Windows(outcome.Arranged)} angeordnet." : $"{outcome.Arranged} von {Texts.WindowsDative(outcome.Total)} angeordnet.", true, Texts.Describe(outcome.Problems), "Zurück zur vorherigen Anordnung", new Do(undo)),
        OutcomeKind.Failed => new("Kein Fenster ließ sich anordnen. Dein Desktop ist wie vorher.", true, Texts.Describe(outcome.Problems)),
        _ => Refused(outcome.Kind),
    };

    public static Notice AfterSave(Workspace saved) => new($"Gespeichert mit {Texts.WindowsDative(saved.Windows.Count)}.");

    /// <summary>What came of connecting the bookmark with the chosen tab.</summary>
    public static Notice AfterLink(Notice saved, PageTarget page, LinkResult result) => saved with
    {
        Details = [result switch
        {
            LinkResult.Done => "Dein Lesezeichen sitzt jetzt oben rechts auf der Kursseite.",
            LinkResult.NeedsAccess => $"Chrome fragt noch, ob das Lesezeichen auf {PageAddress.Domain(page.Url)} erscheinen darf.",
            _ => "Chrome hat nicht geantwortet. Das Lesezeichen erscheint, sobald du den Workspace startest.",
        }],
    };

    public static Notice AfterEnd(Outcome outcome, bool restored) => outcome.Kind switch
    {
        OutcomeKind.Done => new(restored ? "Desktop wiederhergestellt." : "Workspace beendet. Alle Fenster bleiben, wo sie sind."),
        OutcomeKind.Partial => new("Desktop nur teilweise wiederhergestellt.", true, Texts.Describe(outcome.Problems)),
        _ => Refused(outcome.Kind),
    };

    private static Notice Refused(OutcomeKind kind) => new(kind switch
    {
        OutcomeKind.Busy => "Es läuft gerade noch eine andere Aktion.",
        OutcomeKind.NothingToRestore => "Die Fenster von vorher gibt es nicht mehr. Es wurde nichts verändert.",
        OutcomeKind.Locked => "Dein PC ist gesperrt. Es wurde nichts verändert.",
        _ => "Der Workspace hat sich inzwischen geändert. Versuch es noch einmal.",
    }, true);
}

public static class Texts
{
    public static string Windows(int count) => count == 1 ? "1 Fenster" : $"{count} Fenster";
    public static string WindowsDative(int count) => count == 1 ? "1 Fenster" : $"{count} Fenstern";
    public static string Others(int count) => count == 1 ? "1 weiteres" : $"{count} weitere";

    public static IReadOnlyList<string> Describe(IReadOnlyList<WindowProblem>? problems) => [.. (problems ?? []).Select(p => p.AppName + (p.Problem switch
    {
        Problem.Missing => " ist nicht geöffnet.",
        Problem.NotOpened => " hat sich nicht geöffnet.",
        Problem.Closed => " wurde inzwischen geschlossen.",
        Problem.NotResponding => " reagiert gerade nicht.",
        Problem.PageWithoutExtension => " steht bereit, aber ohne die gespeicherte Seite. Dafür braucht Chrome die Erweiterung von Personal OS.",
        Problem.PageWithOldExtension => " steht bereit, aber ohne die gespeicherte Seite. Lade dafür die Erweiterung in Chrome neu.",
        Problem.PageUnclear => " steht bereit, aber ohne die gespeicherte Seite. Zwei Fenster waren nicht zu unterscheiden.",
        Problem.PageFailed => " hat die gespeicherte Seite nicht geöffnet.",
        Problem.PageUnlinked => " zeigt deine Kursseite. Für das Lesezeichen braucht Chrome die Erweiterung von Personal OS.",
        Problem.Protected => " läuft mit Administratorrechten und lässt sich nicht verschieben.",
        _ => " ließ sich nicht genau anordnen.",
    }))];

    /// <summary>One line for each kind of change, the rest is counted.</summary>
    public static IReadOnlyList<string> Describe(IReadOnlyList<WindowDrift> drifts)
    {
        var lines = drifts.Select(d => d.AppName + (d.Drift switch
        {
            Drift.Moved => " steht nicht mehr an seinem Platz.",
            Drift.Minimized => " ist minimiert.",
            Drift.Reopened => " wurde neu geöffnet.",
            _ => " ist nicht mehr geöffnet.",
        })).ToList();
        if (lines.Count <= 4) return [.. lines.Distinct()];
        return [.. lines.Take(3), $"{lines.Count - 3} weitere Fenster weichen ab."];
    }

    /// <summary>"Discord, Spotify und 2 weitere"</summary>
    public static string List(IEnumerable<string> names)
    {
        var all = names.Distinct().ToList();
        return all.Count switch
        {
            0 => "",
            1 => all[0],
            <= 3 => $"{string.Join(", ", all.SkipLast(1))} und {all[^1]}",
            _ => $"{all[0]}, {all[1]} und {all.Count - 2} weitere",
        };
    }
}

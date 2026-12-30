using System.Collections.Concurrent;

namespace PersonalOS.Companion.Core;

/// <summary>Keeps workspaces and the running session, and is the only one who changes the desktop.</summary>
public sealed class CompanionService
{
    private readonly IDesktop desktop;
    private readonly Store store;
    private readonly TimeProvider time;
    private readonly SemaphoreSlim gate = new(1, 1);
    private readonly Lock editing = new();
    private List<Workspace> workspaces;
    /// <summary>The session comes from an earlier run, and nobody has seen yet that the windows still fit.</summary>
    private bool isUnconfirmed;

    public CompanionService(IDesktop desktop, Store store, TimeProvider? time = null)
    {
        (this.desktop, this.store, this.time) = (desktop, store, time ?? TimeProvider.System);
        workspaces = [.. store.LoadWorkspaces()];
        Session = store.LoadSession();
        if (Active is null && Session is not null) SetSession(null);
        isUnconfirmed = Session is not null;
        ReviewSession();
    }

    /// <summary>After every change to a workspace or the session, on whatever thread it happened.</summary>
    public event Action? Changed;

    /// <summary>False while the PC is locked.</summary>
    public bool IsUsable => desktop.IsUsable;

    /// <summary>By name.</summary>
    public IReadOnlyList<Workspace> Workspaces => [.. workspaces.OrderBy(w => w.Name, StringComparer.CurrentCultureIgnoreCase)];

    public Session? Session { get; private set; }

    public Workspace? Active => Session is { } session ? Find(session.WorkspaceId) : null;

    public Workspace? Find(Guid id) => workspaces.FirstOrDefault(w => w.Id == id);

    public DesktopSnapshot ReadDesktop() => desktop.Read();

    /// <summary>
    /// After a restart or an update: what is no longer as the session left it. Never moves a window and never
    /// touches the session. Once everything fits, or was applied again, it stays silent until the next restart.
    /// </summary>
    public IReadOnlyList<WindowDrift> ReviewSession()
    {
        if (!isUnconfirmed || Session is not { } session || Active is not { } workspace) return [];
        var drifts = Review.Of(session, workspace, desktop.Read());
        isUnconfirmed = drifts.Count > 0;
        return drifts;
    }

    /// <summary>
    /// After signing out or a restart none of the windows from before the start exist any more. Restoring would
    /// bring nothing back then, only minimize everything.
    /// </summary>
    public bool CanRestore => Session is { } session && CanRestoreOn(session, desktop.Read());

    private static bool CanRestoreOn(Session session, DesktopSnapshot now) => session.Original.Windows.Count == 0
        ? session.Placed.Any(k => now.Find(k) is not null)
        : session.Original.Windows.Any(w => now.Find(w.Key) is not null);

    // MARK: Workspaces

    /// <summary>Saves an arrangement. An existing workspace is only replaced if it is named.</summary>
    /// <returns>Null if the name is empty or taken, or no window is left.</returns>
    public Workspace? Save(string name, IReadOnlyList<MonitorInfo> monitors, IReadOnlyList<SavedWindow> windows, Guid? replacing = null)
    {
        name = name.Trim();
        if (name.Length is 0 or > Workspace.MaxNameLength || windows.Count == 0) return null;
        if (workspaces.Any(w => w.Id != replacing && Workspace.SameName(w.Name, name))) return null;
        var old = replacing is { } id ? Find(id) : null;
        if (replacing is not null && old is null) return null;
        var saved = new Workspace(old?.Id ?? Guid.NewGuid(), (old?.Revision ?? 0) + 1, name, time.GetUtcNow(), monitors, windows);
        Put(saved);
        Changed?.Invoke();
        return saved;
    }

    /// <returns>False while it is active.</returns>
    public bool Delete(Guid id)
    {
        if (Session?.WorkspaceId == id) return false;
        lock (editing)
        {
            var left = workspaces.Where(w => w.Id != id).ToList();
            store.SaveWorkspaces(left);
            workspaces = left;
        }
        Changed?.Invoke();
        return true;
    }

    /// <summary>Takes over the name from the library. The arrangement and its revision stay.</summary>
    public void Rename(Guid id, string name)
    {
        lock (editing)
        {
            if (Find(id) is not { } workspace || workspace.Name == name || name.Trim() == "") return;
            Put(workspace with { Name = name });
        }
        Changed?.Invoke();
    }

    private void Put(Workspace workspace)
    {
        lock (editing)
        {
            var changed = workspaces.Where(w => w.Id != workspace.Id).Append(workspace).ToList();
            store.SaveWorkspaces(changed);
            workspaces = changed;
        }
    }

    private void SetSession(Session? session)
    {
        store.SaveSession(session);
        Session = session;
    }

    // MARK: Commands

    /// <summary>Looks at windows and monitors without changing anything.</summary>
    public StartCheck Check(Workspace workspace, IReadOnlyDictionary<Guid, WindowKey>? chosen = null)
    {
        var now = desktop.Read();
        var monitors = Monitors.Match(workspace.Monitors, now.Monitors);
        var missing = Monitors.InOrder(workspace.Monitors.Where(m => !monitors.ContainsKey(m.Id) && workspace.Windows.Any(w => w.MonitorId == m.Id)));
        return new(workspace, now, Matching.Match(workspace.Windows, now.Windows, chosen), monitors, missing);
    }

    /// <summary>Carries out one command at a time.</summary>
    public async Task<Outcome> Execute(Command command)
    {
        if (!await gate.WaitAsync(0)) return new(OutcomeKind.Busy);
        try
        {
            return await Task.Run(() =>
            {
                if (command.ExpectedSession != Session?.Id) return new(OutcomeKind.Outdated);
                if (!desktop.IsUsable) return new(OutcomeKind.Locked);
                return command switch
                {
                    StartCommand start => Start(start),
                    EndCommand end => End(end),
                    UndoStartCommand => UndoStart(),
                    _ => throw new ArgumentOutOfRangeException(nameof(command)),
                };
            });
        }
        finally
        {
            gate.Release();
            Changed?.Invoke();
        }
    }

    private Outcome Start(StartCommand command)
    {
        if (Find(command.WorkspaceId) is not { } workspace || workspace.Revision != command.ExpectedRevision) return new(OutcomeKind.Outdated);
        var check = Check(workspace, command.Chosen);
        var matches = check.Windows.Where(w => w.Kind == MatchKind.Found).ToList();
        if (matches.Count == 0 && check.Windows.All(w => w.Kind == MatchKind.Missing)) return new(OutcomeKind.WindowMissing, 0, workspace.Windows.Count);
        if (check.MissingMonitors.Count > 0 && !command.AllowOtherMonitor) return new(OutcomeKind.MonitorMissing, 0, workspace.Windows.Count);
        if (check.Windows.Any(w => w.Kind == MatchKind.Unsure)) return new(OutcomeKind.NeedsChoice, 0, workspace.Windows.Count);
        if (matches.Count < check.Windows.Count && !command.AllowMissing) return new(OutcomeKind.WindowMissing, 0, workspace.Windows.Count);

        // The way back is on disk before the first window moves.
        var before = Session;
        var now = check.Desktop;
        workspace = Remember(workspace, matches);
        SetSession(new(before?.Id ?? Guid.NewGuid(), workspace.Id, workspace.Revision, time.GetUtcNow(),
            before?.Original ?? now, now, before?.WorkspaceId, [.. matches.Select(m => m.Window!.Key)]));

        var results = new ConcurrentDictionary<WindowKey, MoveResult>();
        Parallel.ForEach(matches, match =>
        {
            var monitor = check.Monitors.GetValueOrDefault(match.Saved.MonitorId) ?? Monitors.Primary(now.Monitors);
            results[match.Window!.Key] = desktop.Place(match.Window.Key, match.Saved.Frame.In(monitor.WorkArea), match.Saved.IsMaximized);
        });
        var arranged = results.Values.Count(r => r == MoveResult.Done);
        if (results.Values.All(r => r is not (MoveResult.Done or MoveResult.Elsewhere)))
        {
            SetSession(before);
            return new(OutcomeKind.Failed, 0, workspace.Windows.Count, 0, Problems());
        }

        var others = now.Windows.Where(w => w.State != WindowState.Minimized && !results.ContainsKey(w.Key)).ToList();
        var minimized = MinimizeAll(others, out var stubborn);
        desktop.Stack([.. matches.Select(m => m.Window!.Key).Where(k => results[k] is MoveResult.Done or MoveResult.Elsewhere)]);

        var after = desktop.Read();
        SetSession(Session! with { Arranged = after with { Windows = [.. after.Windows.Where(w => results.ContainsKey(w.Key))] } });
        isUnconfirmed = false;

        var problems = Problems().Concat(stubborn).ToList();
        return new(problems.Count == 0 ? OutcomeKind.Done : OutcomeKind.Partial, arranged, workspace.Windows.Count, minimized, problems);

        List<WindowProblem> Problems() =>
        [
            .. check.Windows.Where(w => w.Kind == MatchKind.Missing).Select(w => new WindowProblem(w.Saved.AppName, w.Saved.Label, Problem.Missing)),
            .. matches.Where(m => results[m.Window!.Key] != MoveResult.Done).Select(m => Describe(m.Window!, results[m.Window!.Key])),
        ];
    }

    /// <summary>
    /// Remembers which windows stood for the saved ones, so that a choice is not asked for twice. A window of another
    /// program is a change to the workspace.
    /// </summary>
    private Workspace Remember(Workspace workspace, IReadOnlyList<WindowMatch> matches)
    {
        var isChanged = false;
        var windows = workspace.Windows.Select(saved =>
        {
            if (matches.FirstOrDefault(m => m.Saved.Id == saved.Id)?.Window is not { } window) return saved;
            if (string.Equals(saved.AppId, window.AppId, StringComparison.OrdinalIgnoreCase)) return saved with { LastSeen = window.Key, AppPath = window.AppPath };
            isChanged = true;
            return saved with { AppId = window.AppId, AppName = window.AppName, AppPath = window.AppPath, ClassName = window.ClassName, Title = window.Title, LastSeen = window.Key };
        }).ToList();
        lock (editing)
        {
            // Only the name can have changed in the meantime.
            var updated = workspace with { Name = Find(workspace.Id)?.Name ?? workspace.Name, Windows = windows, Revision = workspace.Revision + (isChanged ? 1 : 0) };
            Put(updated);
            return updated;
        }
    }

    private Outcome End(EndCommand command)
    {
        if (Session is not { } session) return new(OutcomeKind.Outdated);
        if (command.Restore && !CanRestoreOn(session, desktop.Read())) return new(OutcomeKind.NothingToRestore);
        var outcome = command.Restore ? Restore(session.Original) : new(OutcomeKind.Done);
        SetSession(null);
        return outcome;
    }

    private Outcome UndoStart()
    {
        if (Session is not { } session) return new(OutcomeKind.Outdated);
        var outcome = Restore(session.Before);
        SetSession(session.PreviousWorkspaceId is { } previous && Find(previous) is { } workspace
            ? session with
            {
                WorkspaceId = previous, WorkspaceRevision = workspace.Revision, PreviousWorkspaceId = null, Before = session.Original,
                Arranged = previous == session.WorkspaceId ? session.Arranged : null,
            }
            : null);
        // Applying again was taken back, so the windows are as changed as before.
        isUnconfirmed = Session is not null && session.PreviousWorkspaceId == session.WorkspaceId;
        return outcome;
    }

    /// <summary>
    /// Brings a desktop back. Closed windows stay closed, windows opened since are only minimized.
    /// </summary>
    private Outcome Restore(DesktopSnapshot wanted)
    {
        var now = desktop.Read();
        var isSameDesk = Monitors.InOrder(wanted.Monitors).SequenceEqual(Monitors.InOrder(now.Monitors));
        var map = Monitors.Match(wanted.Monitors, now.Monitors);
        var there = wanted.Windows.Where(w => now.Find(w.Key) is not null).ToList();
        var results = new ConcurrentDictionary<WindowKey, MoveResult>();
        Parallel.ForEach(there, window =>
        {
            var monitor = Monitors.Containing(window.State == WindowState.Minimized ? window.NormalFrame : window.Frame, wanted.Monitors);
            var normal = Monitors.Moved(window.NormalFrame, wanted.Monitors, monitor);
            if (now.Find(window.Key) is { } today && isSameDesk && today.State == window.State && today.NormalFrame == window.NormalFrame
                && (window.State == WindowState.Minimized || today.Frame == window.Frame)) results[window.Key] = MoveResult.Done;
            else if (window.State == WindowState.Minimized) results[window.Key] = desktop.Minimize(window.Key, OnToday(window.NormalFrame), window.ReturnsMaximized);
            else if (window.State == WindowState.Maximized) results[window.Key] = desktop.Place(window.Key, OnToday(normal), maximized: true);
            else results[window.Key] = desktop.Place(window.Key, OnToday(window.Frame), maximized: false);

            // On the same desk exactly as before, otherwise in the same place of today's monitor.
            PixelRect OnToday(PixelRect frame)
            {
                if (isSameDesk) return frame;
                var target = map.GetValueOrDefault(monitor.Id) ?? Monitors.Primary(now.Monitors);
                return RelativeRect.Of(frame, monitor.WorkArea).In(target.WorkArea);
            }
        });
        var known = wanted.Windows.Select(w => w.Key).ToHashSet();
        var minimized = MinimizeAll(now.Windows.Where(w => w.State != WindowState.Minimized && !known.Contains(w.Key)), out var stubborn);
        desktop.Stack([.. there.Where(w => w.State != WindowState.Minimized && (results[w.Key] is MoveResult.Done or MoveResult.Elsewhere)).Select(w => w.Key)]);

        // A window closed during the last moment is no problem, it was allowed to be.
        var problems = there.Where(w => results[w.Key] is not (MoveResult.Done or MoveResult.Gone)).Select(w => Describe(w, results[w.Key])).Concat(stubborn).ToList();
        return new(problems.Count == 0 ? OutcomeKind.Done : OutcomeKind.Partial,
            results.Values.Count(r => r == MoveResult.Done), there.Count, minimized, problems);
    }

    private int MinimizeAll(IEnumerable<DesktopWindow> windows, out IReadOnlyList<WindowProblem> stubborn)
    {
        var results = windows.AsParallel().Select(w => (Window: w, Result: desktop.Minimize(w.Key))).ToList();
        stubborn = [.. results.Where(r => r.Result is not (MoveResult.Done or MoveResult.Gone)).Select(r => Describe(r.Window, r.Result))];
        return results.Count(r => r.Result == MoveResult.Done);
    }

    private static WindowProblem Describe(DesktopWindow window, MoveResult result) => new(window.AppName, window.Label, result switch
    {
        MoveResult.Gone => Problem.Closed,
        MoveResult.NotResponding => Problem.NotResponding,
        MoveResult.Refused => Problem.Protected,
        _ => Problem.Elsewhere,
    });
}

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

    /// <summary>How long opened programs may take.</summary>
    public Patience Patience { get; init; } = new();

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
    /// <remarks>Notes the project of every editor window. Pages are noted only if they were chosen.</remarks>
    /// <returns>Null if the name is empty or taken, or no window is left.</returns>
    public Workspace? Save(string name, IReadOnlyList<MonitorInfo> monitors, IReadOnlyList<SavedWindow> windows, Guid? replacing = null)
    {
        name = name.Trim();
        if (name.Length is 0 or > Workspace.MaxNameLength || windows.Count == 0) return null;
        if (workspaces.Any(w => w.Id != replacing && Workspace.SameName(w.Name, name))) return null;
        var old = replacing is { } id ? Find(id) : null;
        if (replacing is not null && old is null) return null;
        if (windows.Count(w => w.Content?.Page?.Kind == PageKind.Course) > 1) return null;
        var saved = new Workspace(old?.Id ?? Guid.NewGuid(), (old?.Revision ?? 0) + 1, name, time.GetUtcNow(), monitors, WithContents(windows), old?.IsRenamed ?? false);
        Put(saved);
        KeepPages();
        Changed?.Invoke();
        return saved;
    }

    private IReadOnlyList<SavedWindow> WithContents(IReadOnlyList<SavedWindow> windows)
    {
        var open = desktop.Read().Windows;
        return [.. windows.Select(saved =>
            desktop.ProjectOf(saved.AppId, open.FirstOrDefault(w => w.Key == saved.LastSeen)?.Title ?? saved.Title) is { } project ? saved with { Content = new(project) } : saved)];
    }

    /// <summary>
    /// Changes a workspace that is there. It stays the same one, and whatever wasn't touched stays as it is now, not
    /// as it was when somebody began to edit. Neither the desktop nor the running session changes.
    /// </summary>
    /// <returns>Null if the name is empty or taken, no window is left or the workspace is gone.</returns>
    public Workspace? Edit(WorkspaceDraft draft)
    {
        Workspace saved;
        lock (editing)
        {
            if (Find(draft.Id) is not { } old) return null;
            var name = draft.Name?.Trim() ?? old.Name;
            if (name.Length is 0 or > Workspace.MaxNameLength || draft.Windows.Count == 0) return null;
            if (workspaces.Any(w => w.Id != old.Id && Workspace.SameName(w.Name, name))) return null;
            var added = WithContents([.. draft.Windows.Select(d => d.Window).Where(w => old.Windows.All(o => o.Id != w.Id))]).ToDictionary(w => w.Id);
            List<SavedWindow> windows = [.. draft.Windows.Select(change =>
            {
                if (old.Windows.FirstOrDefault(w => w.Id == change.Window.Id) is not { } window) return added[change.Window.Id];
                if (change.HasNewPlace) window = window with { MonitorId = change.Window.MonitorId, Frame = change.Window.Frame, IsMaximized = change.Window.IsMaximized, LastSeen = change.Window.LastSeen };
                return change.HasNewContent ? window with { Content = change.Window.Content } : window;
            })];
            if (windows.Count(w => w.Content?.Page?.Kind == PageKind.Course) > 1) return null;
            // Which page is shown changes nothing about the arrangement, for the session as little as for the iPhone.
            var isRearranged = draft.Monitors is not null || !windows.Select(w => w with { Content = null }).SequenceEqual(old.Windows.Select(w => w with { Content = null }));
            var isChanged = isRearranged || !windows.SequenceEqual(old.Windows);
            if (!isChanged && name == old.Name) return old;
            saved = old with
            {
                Name = name, IsRenamed = old.IsRenamed || name != old.Name, Monitors = draft.Monitors ?? old.Monitors, Windows = windows,
                Revision = old.Revision + (isRearranged ? 1 : 0), SavedAt = isChanged ? time.GetUtcNow() : old.SavedAt,
            };
            Put(saved);
        }
        KeepPages();
        Changed?.Invoke();
        return saved;
    }

    /// <summary>The library has the new name.</summary>
    public void ConfirmName(Guid id, string name)
    {
        lock (editing)
            if (Find(id) is { IsRenamed: true } workspace && workspace.Name == name) Put(workspace with { IsRenamed = false });
    }

    // MARK: Reading

    /// <summary>All courses. There is one in a workspace at most.</summary>
    public IReadOnlyList<PageTarget> Courses => [.. workspaces.SelectMany(w => w.Windows).Select(w => w.Content?.Page).OfType<PageTarget>().Where(p => p.Kind == PageKind.Course)];

    /// <summary>
    /// Takes over where somebody is in a course. No new revision: the arrangement stays, and nobody else needs to
    /// know.
    /// </summary>
    /// <returns>What is saved now, or null if this course is no longer the one that belongs to a workspace.</returns>
    public PageTarget? Record(Guid target, ReadingChange change, string url, string title, ReadingSpot? spot)
    {
        lock (editing)
        {
            foreach (var workspace in workspaces)
            {
                if (workspace.Windows.FirstOrDefault(w => w.Content?.Page is { Kind: PageKind.Course } p && p.Id == target) is not { } window) continue;
                var page = window.Content!.Page!;
                // Another site is never the same course.
                if (!PageAddress.IsSameSite(url, page.Url) || spot is { IsValid: false }) return page;
                var next = change == ReadingChange.Learned
                    ? PageAddress.IsSame(url, page.Url) ? page : page with { Url = url, Title = Shorten(title), Spot = null }
                    : page with { Url = url, Title = Shorten(title), Spot = spot };
                if (next != page) Put(workspace with { Windows = [.. workspace.Windows.Select(w => w.Id == window.Id ? w with { Content = w.Content! with { Page = next } } : w)] });
                return next;
            }
            return null;
        }

        static string Shorten(string text) => text.Length <= 300 ? text : text[..300];
    }

    public BrowserSnapshot? ReadBrowser() => desktop.ReadBrowser(desktop.Read());

    /// <summary>Lets the tab that was chosen in the panel follow the reading from now on.</summary>
    public LinkResult Link(PageTarget page, TabChoice? tab) => desktop.LinkPage(page, tab);

    private void KeepPages()
    {
        var courses = Courses;
        _ = Task.Run(() => desktop.KeepPages(courses));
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
        KeepPages();
        Changed?.Invoke();
        return true;
    }

    /// <summary>Takes over the name from the library, unless this PC has a newer one. The arrangement and its revision stay.</summary>
    /// <param name="isOwn">Decided on this PC, so it goes ahead of everything else.</param>
    public void Rename(Guid id, string name, bool isOwn = false)
    {
        lock (editing)
        {
            if (Find(id) is not { } workspace || workspace.Name == name || workspace.IsRenamed && !isOwn || name.Trim() == "") return;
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
        // Saved before projects were noted: the title still tells.
        workspace = workspace with { Windows = [.. workspace.Windows.Select(w => w.Content is null && desktop.ProjectOf(w.AppId, w.Title) is { } project ? w with { Content = new(project) } : w)] };
        var browser = workspace.Windows.Any(w => w.Content is { Tabs: not null } or { Page: not null }) && now.Windows.Any(w => Browser.HasTabs(w.AppId)) ? desktop.ReadBrowser(now) : null;
        var projects = new Dictionary<WindowKey, string?>();
        var monitors = Monitors.Match(workspace.Monitors, now.Monitors);
        var missing = Monitors.InOrder(workspace.Monitors.Where(m => !monitors.ContainsKey(m.Id) && workspace.Windows.Any(w => w.MonitorId == m.Id)));
        var windows = Matching.Match(workspace.Windows, now.Windows, chosen, Shows);
        return new(workspace, now, windows, monitors, missing, windows.Where(w => w.Kind == MatchKind.Missing && desktop.CanOpen(w.Saved)).Select(w => w.Saved.Id).ToHashSet());

        bool? Shows(SavedWindow saved, DesktopWindow window)
        {
            if (!string.Equals(saved.AppId, window.AppId, StringComparison.OrdinalIgnoreCase)) return null;
            if (saved.Content?.Project is { } project)
            {
                if (!projects.TryGetValue(window.Key, out var there)) projects[window.Key] = there = desktop.ProjectOf(window.AppId, window.Title);
                return string.Equals(project, there, StringComparison.OrdinalIgnoreCase);
            }
            if (saved.Content is null || browser is null) return null;
            if (saved.Content.Page is { } page)
            {
                if (window.Key != saved.LastSeen) return browser.Find(window.Key) is { } other ? Has(other, page) : null;
                // The window from last time, unless the tab was moved to another one since.
                return browser.Find(window.Key) is { } last && !Has(last, page)
                    && browser.Windows.Any(w => w.Key is { } key && Has(w, page) && workspace.Windows.All(s => s.LastSeen != key)) ? false : null;
            }
            // The very same window stays the one, however far somebody has browsed on in it.
            if (saved.Content.Tabs is null || window.Key == saved.LastSeen || browser.Find(window.Key) is not { } content) return null;
            return saved.Content.SharesTabs(content.Tabs.Select(t => t.Url));
        }

        static bool Has(BrowserWindow window, PageTarget page) => window.Tabs.Any(t => PageAddress.IsSame(t.Url, page.Url));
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
        if (check.Windows.All(check.IsMissing)) return new(OutcomeKind.WindowMissing, 0, workspace.Windows.Count);
        if (check.MissingMonitors.Count > 0 && !command.AllowOtherMonitor) return new(OutcomeKind.MonitorMissing, 0, workspace.Windows.Count);
        if (check.Windows.Any(w => w.Kind == MatchKind.Unsure)) return new(OutcomeKind.NeedsChoice, 0, workspace.Windows.Count);
        if (check.Windows.Any(check.IsMissing) && !command.AllowMissing) return new(OutcomeKind.WindowMissing, 0, workspace.Windows.Count);

        var results = new ConcurrentDictionary<WindowKey, MoveResult>();
        // Only once everything else is settled. What was open before they came is the desktop to return to.
        var opening = new Opening(desktop, Patience, check.Desktop.Windows.Select(w => w.Key));
        var toOpen = check.Windows.Where(w => check.Openable.Contains(w.Saved.Id)).Select(w => w.Saved).ToList();
        if (toOpen.Count > 0)
        {
            matches.AddRange(opening.Open(toOpen));
            // In the order of the workspace, front to back.
            matches = [.. workspace.Windows.Select(w => matches.FirstOrDefault(m => m.Saved.Id == w.Id)).OfType<WindowMatch>()];
            if (!desktop.IsUsable) return new(OutcomeKind.Locked);
            if (matches.Count == 0) return new(OutcomeKind.Failed, 0, workspace.Windows.Count, 0, Problems());
        }

        // The way back is on disk before the first window moves.
        var before = Session;
        var now = check.Desktop;
        workspace = Remember(workspace, matches);
        SetSession(new(before?.Id ?? Guid.NewGuid(), workspace.Id, workspace.Revision, time.GetUtcNow(),
            before?.Original ?? now, now, before?.WorkspaceId, [.. matches.Select(m => m.Window!.Key)]));

        Place(matches);
        if (toOpen.Count > 0) Settle();
        var arranged = results.Values.Count(r => r == MoveResult.Done);
        if (results.Values.All(r => r is not (MoveResult.Done or MoveResult.Elsewhere)))
        {
            SetSession(before);
            return new(OutcomeKind.Failed, 0, workspace.Windows.Count, 0, Problems());
        }

        // Programs that were just opened may have brought more windows than one.
        var others = (toOpen.Count > 0 ? desktop.Read() : now).Windows.Where(w => w.State != WindowState.Minimized && !results.ContainsKey(w.Key)).ToList();
        var minimized = MinimizeAll(others, out var stubborn);
        desktop.Stack([.. matches.Select(m => m.Window!.Key).Where(k => results[k] is MoveResult.Done or MoveResult.Elsewhere)]);

        // Only now that every window stands in its own place, it is certain which one the browser means.
        List<WindowProblem> unshown = [];
        foreach (var match in matches.Where(m => results[m.Window!.Key] is MoveResult.Done or MoveResult.Elsewhere))
        {
            // Read again: somebody may have read on while programs were opening.
            if (Find(workspace.Id)?.Windows.FirstOrDefault(w => w.Id == match.Saved.Id)?.Content?.Page is not { } page) continue;
            if (Describe(desktop.ShowPage(match.Window!.Key, page, isFresh: check.Openable.Contains(match.Saved.Id))) is { } problem) unshown.Add(new(match.Saved.AppName, page.Title, problem));
        }

        var after = desktop.Read();
        SetSession(Session! with { Placed = [.. matches.Select(m => m.Window!.Key)], Arranged = after with { Windows = [.. after.Windows.Where(w => results.ContainsKey(w.Key))] } });
        isUnconfirmed = false;

        var problems = Problems().Concat(stubborn).Concat(unshown).ToList();
        return new(problems.Count == 0 ? OutcomeKind.Done : OutcomeKind.Partial, arranged, workspace.Windows.Count, minimized, problems);

        PixelRect FrameOf(SavedWindow saved) =>
            saved.Frame.In((check.Monitors.GetValueOrDefault(saved.MonitorId) ?? Monitors.Primary(check.Desktop.Monitors)).WorkArea);

        void Place(IEnumerable<WindowMatch> windows) => Parallel.ForEach(windows, match =>
            results[match.Window!.Key] = desktop.Place(match.Window.Key, FrameOf(match.Saved), match.Saved.IsMaximized));

        // Some programs put their window back where it was last, or show a small one first that makes way for the real one.
        void Settle()
        {
            for (var round = 0; round < 4; round++)
            {
                Thread.Sleep(Patience.Steady);
                var seen = desktop.Read();
                var opened = matches.Where(m => check.Openable.Contains(m.Saved.Id)).ToList();
                var gone = opened.Where(m => seen.Find(m.Window!.Key) is null).ToList();
                var moved = opened.Except(gone).Where(m => results[m.Window!.Key] == MoveResult.Done && !IsInPlace(m, seen.Find(m.Window.Key)!)).ToList();
                if (gone.Count == 0 && moved.Count == 0) return;
                Place(moved);
                if (gone.Count == 0) continue;
                var successors = opening.Await([.. gone.Select(m => m.Saved)]);
                foreach (var next in successors)
                {
                    var index = matches.FindIndex(m => m.Saved.Id == next.Saved.Id);
                    results.TryRemove(matches[index].Window!.Key, out _);
                    matches[index] = next;
                }
                Place(successors);
                foreach (var lost in gone.Where(m => successors.All(s => s.Saved.Id != m.Saved.Id))) results[lost.Window!.Key] = MoveResult.Gone;
                if (successors.Count > 0) workspace = Remember(workspace, matches);
                if (successors.Count < gone.Count) return;
            }
        }

        bool IsInPlace(WindowMatch match, DesktopWindow window) => match.Saved.IsMaximized
            ? window.State == WindowState.Maximized
            : window.State == WindowState.Normal && window.Frame.Distance(FrameOf(match.Saved)) <= 40;

        List<WindowProblem> Problems() =>
        [
            .. check.Windows.Where(w => w.Kind == MatchKind.Missing && matches.All(m => m.Saved.Id != w.Saved.Id))
                .Select(w => new WindowProblem(w.Saved.AppName, w.Saved.Label, check.IsMissing(w) ? Problem.Missing : Problem.NotOpened)),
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
        SavedWindow Update(SavedWindow saved)
        {
            if (matches.FirstOrDefault(m => m.Saved.Id == saved.Id)?.Window is not { } window) return saved;
            if (string.Equals(saved.AppId, window.AppId, StringComparison.OrdinalIgnoreCase)) return saved with { LastSeen = window.Key, AppPath = window.AppPath };
            isChanged = true;
            return saved with { AppId = window.AppId, AppName = window.AppName, AppPath = window.AppPath, ClassName = window.ClassName, Title = window.Title, LastSeen = window.Key, Content = null };
        }
        lock (editing)
        {
            // Opening programs takes a while. Name and reading may have changed since.
            var now = Find(workspace.Id) ?? workspace;
            var windows = now.Windows.Select(Update).ToList();
            var updated = now with { Windows = windows, Revision = now.Revision + (isChanged ? 1 : 0) };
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

    private static Problem? Describe(PageResult result) => result switch
    {
        PageResult.Done => null,
        PageResult.Unlinked => Problem.PageUnlinked,
        PageResult.NoExtension => Problem.PageWithoutExtension,
        PageResult.Outdated => Problem.PageWithOldExtension,
        PageResult.Unclear => Problem.PageUnclear,
        _ => Problem.PageFailed,
    };

    private static WindowProblem Describe(DesktopWindow window, MoveResult result) => new(window.AppName, window.Label, result switch
    {
        MoveResult.Gone => Problem.Closed,
        MoveResult.NotResponding => Problem.NotResponding,
        MoveResult.Refused => Problem.Protected,
        _ => Problem.Elsewhere,
    });
}

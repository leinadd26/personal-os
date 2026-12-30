namespace PersonalOS.Companion.Core;

/// <summary>
/// What can be asked of the companion. The panel uses it today, a remote control can later send the same.
/// Every command names what its sender has seen, so that an outdated one is refused instead of carried out.
/// </summary>
public abstract record Command(Guid? ExpectedSession);

/// <summary>Starts a workspace or switches to it.</summary>
/// <param name="Chosen">Windows picked by hand, by the ID of the saved window.</param>
/// <param name="AllowMissing">Arrange the windows that are there if others are not and their programs can't be opened.</param>
/// <param name="AllowOtherMonitor">Put windows of an unplugged monitor on the main one.</param>
public sealed record StartCommand(
    Guid WorkspaceId, int ExpectedRevision, Guid? ExpectedSession,
    IReadOnlyDictionary<Guid, WindowKey>? Chosen = null, bool AllowMissing = false, bool AllowOtherMonitor = false) : Command(ExpectedSession);

/// <summary>Ends the workspace, with or without the desktop from before.</summary>
public sealed record EndCommand(Guid? ExpectedSession, bool Restore) : Command(ExpectedSession);

/// <summary>Takes back the latest start. After a switch the workspace before it is active again.</summary>
public sealed record UndoStartCommand(Guid? ExpectedSession) : Command(ExpectedSession);

public enum OutcomeKind
{
    Done,
    /// <summary>Carried out, but not every window did what it should.</summary>
    Partial,
    // Nothing was changed:
    /// <summary>Another action is still running.</summary>
    Busy,
    /// <summary>The PC is locked.</summary>
    Locked,
    /// <summary>The workspace or the session is not what the sender has seen.</summary>
    Outdated,
    NeedsChoice,
    WindowMissing,
    MonitorMissing,
    /// <summary>None of the windows from before the start exist any more, as after a restart of the PC.</summary>
    NothingToRestore,
    /// <summary>None of the windows could be arranged. The desktop is as before.</summary>
    Failed,
}

public enum Problem
{
    Missing,
    /// <summary>Its program was started, but no window came.</summary>
    NotOpened,
    Closed, NotResponding, Protected, Elsewhere,
    /// <summary>The window is in its place, but its page could not be shown, for one of these reasons.</summary>
    PageWithoutExtension, PageWithOldExtension, PageUnclear, PageFailed,
    /// <summary>The page is there, only its bookmark isn't.</summary>
    PageUnlinked,
}

public sealed record WindowProblem(string AppName, string Label, Problem Problem);

/// <param name="Arranged">How many windows stand where they should.</param>
/// <param name="Total">How many there should be.</param>
/// <param name="Minimized">How many others were minimized.</param>
public sealed record Outcome(OutcomeKind Kind, int Arranged = 0, int Total = 0, int Minimized = 0, IReadOnlyList<WindowProblem>? Problems = null)
{
    public bool IsCarriedOut => Kind is OutcomeKind.Done or OutcomeKind.Partial;
}

/// <summary>What a start would meet right now.</summary>
public sealed record StartCheck(
    Workspace Workspace, DesktopSnapshot Desktop, IReadOnlyList<WindowMatch> Windows,
    IReadOnlyDictionary<string, MonitorInfo> Monitors, IReadOnlyList<MonitorInfo> MissingMonitors, IReadOnlySet<Guid> Openable)
{
    /// <summary>Not open, and its program can't be opened either.</summary>
    public bool IsMissing(WindowMatch match) => match.Kind == MatchKind.Missing && !Openable.Contains(match.Saved.Id);

    /// <summary>Programs that a start opens first.</summary>
    public bool OpensPrograms => Windows.Any(w => w.Kind == MatchKind.Missing && !IsMissing(w));

    public OutcomeKind? Obstacle =>
        Windows.All(IsMissing) ? OutcomeKind.WindowMissing
        : MissingMonitors.Count > 0 ? OutcomeKind.MonitorMissing
        : Windows.Any(w => w.Kind == MatchKind.Unsure) ? OutcomeKind.NeedsChoice
        : Windows.Any(IsMissing) ? OutcomeKind.WindowMissing
        : null;
}

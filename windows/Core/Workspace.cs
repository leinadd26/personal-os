namespace PersonalOS.Companion.Core;

/// <summary>A saved arrangement. The ID never changes, the revision grows with every change to it.</summary>
/// <param name="IsRenamed">Named anew on this PC, and the library doesn't know yet.</param>
public sealed record Workspace(
    Guid Id, int Revision, string Name, DateTimeOffset SavedAt,
    IReadOnlyList<MonitorInfo> Monitors, IReadOnlyList<SavedWindow> Windows, bool IsRenamed = false)
{
    public const int MaxNameLength = 40;

    public static bool SameName(string a, string b) => string.Equals(a.Trim(), b.Trim(), StringComparison.CurrentCultureIgnoreCase);
}

/// <summary>One window of an arrangement. Windows are ordered from front to back.</summary>
/// <param name="Frame">Relative to the work area. The normal position if the window is maximized.</param>
/// <param name="Content">Project or tabs. Null if the program has none, or they could not be read.</param>
/// <param name="LastSeen">The window it stood for last. Only valid as long as that window is open.</param>
public sealed record SavedWindow(
    Guid Id, string AppId, string AppName, string AppPath, string ClassName, string Title,
    string MonitorId, RelativeRect Frame, bool IsMaximized, WindowKey? LastSeen,
    WindowContent? Content = null)
{
    public string Label => WindowTitle.WithoutApp(Title, AppName);

    /// <summary>The part of the monitor it covers.</summary>
    public RelativeRect Covers => IsMaximized ? RelativeRect.Full : Frame;
}

/// <summary>One window of an edited workspace, and what of it was really changed.</summary>
/// <param name="HasNewPlace">Takes over monitor, frame and state. Otherwise what is saved stays.</param>
/// <param name="HasNewContent">Takes over the page. Otherwise what is saved stays, with everything read since.</param>
public sealed record DraftWindow(SavedWindow Window, bool HasNewPlace = false, bool HasNewContent = false);

/// <param name="Name">Null if it wasn't changed.</param>
/// <param name="Monitors">Null if the arrangement wasn't changed.</param>
public sealed record WorkspaceDraft(Guid Id, string? Name, IReadOnlyList<MonitorInfo>? Monitors, IReadOnlyList<DraftWindow> Windows);

/// <summary>What is on the screen right now, ready to be saved.</summary>
public static class Arrangement
{
    /// <summary>All windows that are visible. Minimized ones don't belong to it.</summary>
    public static IReadOnlyList<SavedWindow> Capture(DesktopSnapshot desktop) =>
        [.. desktop.Windows.Where(w => w.State != WindowState.Minimized).Select(w => Save(w, desktop.Monitors))];

    private static SavedWindow Save(DesktopWindow window, IReadOnlyList<MonitorInfo> monitors)
    {
        var monitor = Monitors.Containing(window.Frame, monitors);
        var isMaximized = window.State == WindowState.Maximized;
        // The normal position may lie on the monitor it stood on before.
        var frame = isMaximized ? Monitors.Moved(window.NormalFrame, monitors, monitor) : window.Frame;
        return new(Guid.NewGuid(), window.AppId, window.AppName, window.AppPath, window.ClassName, window.Title,
            monitor.Id, RelativeRect.Of(frame, monitor.WorkArea), isMaximized, window.Key);
    }
}

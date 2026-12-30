namespace PersonalOS.Companion.Core;

/// <summary>A saved arrangement. The ID never changes, the revision grows with every change to it.</summary>
public sealed record Workspace(
    Guid Id, int Revision, string Name, DateTimeOffset SavedAt,
    IReadOnlyList<MonitorInfo> Monitors, IReadOnlyList<SavedWindow> Windows)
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

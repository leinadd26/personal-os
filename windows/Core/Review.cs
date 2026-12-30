namespace PersonalOS.Companion.Core;

public enum Drift
{
    /// <summary>Another place, size or monitor.</summary>
    Moved,
    Minimized,
    /// <summary>Closed, but its program has other windows open that could take the place.</summary>
    Reopened,
    Closed,
}

public sealed record WindowDrift(string AppName, Drift Drift);

/// <summary>Compares what a session left on the desktop with what is there. Only looks.</summary>
public static class Review
{
    /// <summary>In pixels. Some programs settle a little by themselves after being placed.</summary>
    private const int Tolerance = 12;

    /// <summary>
    /// Only windows of the workspace count. What was opened beside them is nobody's mistake.
    /// </summary>
    public static IReadOnlyList<WindowDrift> Of(Session session, Workspace workspace, DesktopSnapshot now)
    {
        // How it really turned out. Without that, or if the workspace was saved anew since, how it should be.
        var arranged = session.WorkspaceRevision == workspace.Revision ? session.Arranged : null;
        var expected = arranged is null ? workspace.Windows : Arrangement.Capture(arranged);
        var monitors = Monitors.Match(arranged?.Monitors ?? workspace.Monitors, now.Monitors);
        var known = expected.Select(w => w.LastSeen).ToHashSet();

        List<WindowDrift> drifts = [];
        foreach (var window in expected)
            if (Compare(window) is { } drift) drifts.Add(new(window.AppName, drift));
        return drifts;

        Drift? Compare(SavedWindow window)
        {
            if (window.LastSeen is not { } key || now.Find(key) is not { } today)
                return now.Windows.Any(w => string.Equals(w.AppId, window.AppId, StringComparison.OrdinalIgnoreCase) && !known.Contains(w.Key)) ? Drift.Reopened : Drift.Closed;
            if (today.State == WindowState.Minimized) return Drift.Minimized;
            var monitor = monitors.GetValueOrDefault(window.MonitorId) ?? Monitors.Primary(now.Monitors);
            if (window.IsMaximized != (today.State == WindowState.Maximized) || Monitors.Containing(today.Frame, now.Monitors).Id != monitor.Id) return Drift.Moved;
            if (window.IsMaximized || today.Frame.Distance(window.Frame.In(monitor.WorkArea)) <= Tolerance) return null;
            // A program that stands partly outside by its own will.
            return arranged?.Find(key) is { } then && today.Frame.Distance(then.Frame) <= Tolerance ? null : Drift.Moved;
        }
    }
}

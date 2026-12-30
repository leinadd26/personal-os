namespace PersonalOS.Companion.Core;

/// <summary>
/// What a picture of an arrangement needs, and no more: no paths, no window titles. This is also the part that
/// may later leave the PC.
/// </summary>
public sealed record LayoutPreview(IReadOnlyList<MonitorPreview> Monitors)
{
    public static LayoutPreview Of(IReadOnlyList<MonitorInfo> monitors, IEnumerable<SavedWindow> windows)
    {
        // Drawn from back to front.
        var all = windows.Reverse().ToList();
        return new([.. Core.Monitors.InOrder(monitors).Select(m => new MonitorPreview(m.Id, Core.Monitors.Name(m, monitors), m.Bounds, m.IsPrimary,
            [.. all.Where(w => w.MonitorId == m.Id).Select(w => new WindowPreview(w.Id, w.AppName, w.Covers))]))]);
    }
}

public sealed record MonitorPreview(string Id, string Name, PixelRect Bounds, bool IsPrimary, IReadOnlyList<WindowPreview> Windows);

public sealed record WindowPreview(Guid Id, string Name, RelativeRect Frame);

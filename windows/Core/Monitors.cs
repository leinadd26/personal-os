namespace PersonalOS.Companion.Core;

/// <summary>A connected monitor. Windows' display number is not part of it, because it changes.</summary>
/// <param name="Id">The device's own path. Stays the same as long as it hangs on the same port.</param>
/// <param name="Bounds">The whole screen.</param>
/// <param name="WorkArea">Without the taskbar.</param>
public sealed record MonitorInfo(string Id, PixelRect Bounds, PixelRect WorkArea, bool IsPrimary, double Scale = 1)
{
    /// <summary>The model within the path, for a monitor that hangs on another port now.</summary>
    public string Model => Id.Split('#') is { Length: > 1 } parts ? parts[1] : "";
}

public static class Monitors
{
    public static MonitorInfo Primary(IReadOnlyList<MonitorInfo> monitors) => monitors.FirstOrDefault(m => m.IsPrimary) ?? monitors[0];

    /// <summary>From left to right, as they stand on the desk.</summary>
    public static IReadOnlyList<MonitorInfo> InOrder(IEnumerable<MonitorInfo> monitors) =>
        [.. monitors.OrderBy(m => m.Bounds.X).ThenBy(m => m.Bounds.Y)];

    /// <summary>Where a window belongs: the monitor that shows most of it, otherwise the nearest.</summary>
    public static MonitorInfo Containing(PixelRect rect, IReadOnlyList<MonitorInfo> monitors)
    {
        var best = monitors.MaxBy(m => m.Bounds.Overlap(rect))!;
        if (best.Bounds.Overlap(rect) > 0) return best;
        return monitors.MinBy(m => Math.Pow(m.Bounds.CenterX - rect.CenterX, 2) + Math.Pow(m.Bounds.CenterY - rect.CenterY, 2))!;
    }

    /// <summary>"Hauptmonitor", otherwise where it stands as seen from there.</summary>
    public static string Name(MonitorInfo monitor, IReadOnlyList<MonitorInfo> monitors)
    {
        if (monitor.IsPrimary) return "Hauptmonitor";
        var side = SideOf(monitor, Primary(monitors));
        var same = InOrder(monitors.Where(m => !m.IsPrimary && SideOf(m, Primary(monitors)) == side)).ToList();
        var name = side switch
        {
            Side.Left => "Linker Monitor",
            Side.Right => "Rechter Monitor",
            Side.Above => "Oberer Monitor",
            _ => "Unterer Monitor",
        };
        return same.Count > 1 ? $"{name} {same.IndexOf(monitor) + 1}" : name;
    }

    /// <summary>
    /// Finds today's monitor for each saved one: first the same device, then the same model, then one on the
    /// same side of the main monitor. What is left without one is missing.
    /// </summary>
    public static IReadOnlyDictionary<string, MonitorInfo> Match(IReadOnlyList<MonitorInfo> saved, IReadOnlyList<MonitorInfo> current)
    {
        var found = new Dictionary<string, MonitorInfo>();
        var free = current.ToList();
        void Take(Func<MonitorInfo, MonitorInfo, bool> fits)
        {
            foreach (var monitor in saved.Where(m => !found.ContainsKey(m.Id)))
            {
                if (free.FirstOrDefault(m => fits(monitor, m)) is not { } match) continue;
                found[monitor.Id] = match;
                free.Remove(match);
            }
        }

        bool SameSide(MonitorInfo a, MonitorInfo b) => a.IsPrimary == b.IsPrimary
            && (a.IsPrimary || SideOf(a, Primary(saved)) == SideOf(b, Primary(current)));
        Take((a, b) => a.Id == b.Id);
        Take((a, b) => a.Model != "" && a.Model == b.Model && SameSide(a, b));
        Take(SameSide);
        return found;
    }

    /// <summary>The same place and size on another monitor.</summary>
    public static PixelRect Moved(PixelRect rect, IReadOnlyList<MonitorInfo> monitors, MonitorInfo to) =>
        Containing(rect, monitors) is var from && from.Id == to.Id ? rect : RelativeRect.Of(rect, from.WorkArea).In(to.WorkArea);

    private enum Side { Left, Right, Above, Below }

    private static Side SideOf(MonitorInfo monitor, MonitorInfo primary)
    {
        var x = monitor.Bounds.CenterX - primary.Bounds.CenterX;
        var y = monitor.Bounds.CenterY - primary.Bounds.CenterY;
        // Beside counts as soon as the two don't stand above each other.
        var isBeside = monitor.Bounds.Right <= primary.Bounds.X || monitor.Bounds.X >= primary.Bounds.Right;
        return isBeside || Math.Abs(x) >= Math.Abs(y) ? (x < 0 ? Side.Left : Side.Right) : (y < 0 ? Side.Above : Side.Below);
    }
}

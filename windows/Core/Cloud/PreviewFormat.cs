using System.Text.Json.Nodes;

namespace PersonalOS.Companion.Core.Cloud;

/// <summary>
/// The only picture of the desktop that leaves the PC: monitors, relative places and program names. No titles,
/// paths or device names. The server refuses anything beyond that.
/// </summary>
public static class PreviewFormat
{
    private const int MaxMonitors = 8, MaxWindows = 40;

    public static JsonObject Write(LayoutPreview layout)
    {
        var monitors = layout.Monitors.Take(MaxMonitors).ToList();
        double left = monitors.Min(m => m.Bounds.X), top = monitors.Min(m => m.Bounds.Y);
        var desk = monitors.Max(m => m.Bounds.Right) - left;
        return new() { ["monitors"] = new JsonArray([.. monitors.Select(Monitor)]) };

        JsonNode Monitor(MonitorPreview monitor) => new JsonObject
        {
            ["name"] = Label(monitor.Name, 40), ["isMain"] = monitor.IsPrimary,
            ["x"] = Part((monitor.Bounds.X - left) / desk, 0, 1), ["y"] = Part((monitor.Bounds.Y - top) / desk, 0, 8),
            ["width"] = Part(monitor.Bounds.Width / desk, 0.01, 1), ["height"] = Part(monitor.Bounds.Height / desk, 0.01, 8),
            // Drawn from back to front, so the ones in front are kept.
            ["windows"] = new JsonArray([.. monitor.Windows.TakeLast(MaxWindows).Select(Window)]),
        };

        static JsonNode Window(WindowPreview window) => new JsonObject
        {
            ["app"] = Label(window.Name, 60), ["x"] = Part(window.Frame.X, -2, 2), ["y"] = Part(window.Frame.Y, -2, 2),
            ["width"] = Part(window.Frame.Width, 0, 4), ["height"] = Part(window.Frame.Height, 0, 4),
        };
    }

    private static double Part(double value, double lowest, double highest) => Math.Round(Math.Clamp(value, lowest, highest), 4);

    /// <summary>A program may call itself anything, also something that looks like a path or an address.</summary>
    internal static string Label(string name, int longest)
    {
        var clean = new string([.. name.Where(c => !char.IsControl(c))]).Trim();
        if (clean.Contains('\\') || clean.Contains("://") || clean.StartsWith('/')) clean = "";
        if (clean.Length > longest) clean = clean[..(char.IsHighSurrogate(clean[longest - 1]) ? longest - 1 : longest)].TrimEnd();
        return clean == "" ? "Programm" : clean;
    }
}

namespace PersonalOS.Companion.Core;

/// <summary>What a window shows, so that a start can bring back the same. Never leaves this PC.</summary>
/// <param name="Project">The folder or workspace of an editor, as its URI.</param>
/// <param name="Tabs">The addresses of a browser window, from left to right.</param>
/// <param name="ActiveTab">Which of them was in front.</param>
public sealed record WindowContent(string? Project = null, IReadOnlyList<string>? Tabs = null, int ActiveTab = 0)
{
    private const int MaxTabs = 100;

    /// <summary>Only websites. Chrome's own pages can't be opened from outside.</summary>
    /// <returns>Null if there is none.</returns>
    public static WindowContent? OfTabs(IEnumerable<(string Url, bool IsActive)> tabs)
    {
        var websites = tabs.Where(t => IsWebsite(t.Url)).Take(MaxTabs).ToList();
        return websites.Count == 0 ? null : new(Tabs: [.. websites.Select(t => t.Url)], ActiveTab: Math.Max(0, websites.FindIndex(t => t.IsActive)));
    }

    public static bool IsWebsite(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var address) && (address.Scheme == Uri.UriSchemeHttp || address.Scheme == Uri.UriSchemeHttps);

    /// <summary>Whether at least half of these tabs are open there. Some are always closed or browsed on.</summary>
    public bool SharesTabs(WindowContent other)
    {
        if (Tabs is not { Count: > 0 } mine || other.Tabs is not { } theirs) return false;
        var open = theirs.Select(WithoutPosition).ToHashSet(StringComparer.Ordinal);
        return mine.Count(t => open.Contains(WithoutPosition(t))) * 2 >= mine.Count;

        static string WithoutPosition(string url) => url.Split('#')[0].TrimEnd('/');
    }
}

public static class Browser
{
    /// <summary>A Chrome window with tabs. Websites installed as an app have none.</summary>
    public static bool HasTabs(string appId) =>
        appId.StartsWith("chrome.exe|", StringComparison.OrdinalIgnoreCase) && !appId.Contains("_crx_", StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Which windows on the desktop the browser means. It doesn't know their handles, so the title of the tab in
    /// front has to tell. Two windows that look the same stay open, rather than taking the wrong tabs.
    /// </summary>
    public static IReadOnlyDictionary<WindowKey, WindowContent> Assign(
        IReadOnlyList<DesktopWindow> windows, IReadOnlyList<IReadOnlyList<(string Url, string Title, bool IsActive)>> reported)
    {
        var free = windows.Where(w => HasTabs(w.AppId)).ToList();
        var left = reported.Select(tabs => (Tabs: tabs, Title: WindowTitle.WithoutApp(tabs.FirstOrDefault(t => t.IsActive).Title + " - Google Chrome", "Google Chrome"))).ToList();
        var pairs = new Dictionary<WindowKey, WindowContent>();
        // Chrome may add something: "Lektion 4 – Audio wird wiedergegeben".
        Func<string, string, bool>[] rules = [(label, title) => label == title, (label, title) => title != "" && label.StartsWith(title, StringComparison.Ordinal)];
        foreach (var fits in rules)
            foreach (var entry in left.ToList())
            {
                var fitting = free.Where(w => fits(w.Label, entry.Title)).ToList();
                if (fitting.Count == 1 && left.Count(o => fits(fitting[0].Label, o.Title)) == 1) Pair(fitting[0], entry);
            }
        if (free.Count == 1 && left.Count == 1) Pair(free[0], left[0]);
        return pairs;

        void Pair(DesktopWindow window, (IReadOnlyList<(string Url, string Title, bool IsActive)> Tabs, string Title) entry)
        {
            free.Remove(window);
            left.Remove(entry);
            pairs[window.Key] = WindowContent.OfTabs(entry.Tabs.Select(t => (t.Url, t.IsActive))) ?? new(Tabs: []);
        }
    }
}

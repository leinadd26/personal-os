namespace PersonalOS.Companion.Core;

/// <summary>What a window shows, so that a start can bring back the same. Never leaves this PC.</summary>
/// <param name="Project">The folder or workspace of an editor, as its URI.</param>
/// <param name="Tabs">All addresses of a browser window, as saved before version 13.3. Still opened, no longer noted.</param>
/// <param name="ActiveTab">Which of them was in front.</param>
/// <param name="Page">The one page that belongs to the workspace.</param>
public sealed record WindowContent(string? Project = null, IReadOnlyList<string>? Tabs = null, int ActiveTab = 0, PageTarget? Page = null)
{
    private const int MaxTabs = 100;

    /// <summary>Only websites. Chrome's own pages can't be opened from outside.</summary>
    /// <returns>Null if there is none.</returns>
    public static WindowContent? OfTabs(IEnumerable<(string Url, bool IsActive)> tabs)
    {
        var websites = tabs.Where(t => PageAddress.IsWebsite(t.Url)).Take(MaxTabs).ToList();
        return websites.Count == 0 ? null : new(Tabs: [.. websites.Select(t => t.Url)], ActiveTab: Math.Max(0, websites.FindIndex(t => t.IsActive)));
    }

    /// <summary>Whether at least half of these tabs are open there. Some are always closed or browsed on.</summary>
    public bool SharesTabs(IEnumerable<string> open) =>
        Tabs is { Count: > 0 } mine && mine.Count(t => open.Any(o => PageAddress.IsSame(o, t))) * 2 >= mine.Count;
}

public enum PageKind
{
    /// <summary>Stays as chosen, wherever somebody clicks on to.</summary>
    Fixed,
    /// <summary>Follows the reader from page to page.</summary>
    Course,
}

/// <summary>A page that a start brings to the front.</summary>
/// <param name="Id">New with every choice, so that a tab linked to an earlier one can't change this one.</param>
/// <param name="Spot">Set by hand, and only valid on exactly this page.</param>
public sealed record PageTarget(Guid Id, PageKind Kind, string Url, string Title, ReadingSpot? Spot = null);

/// <summary>A place on a page: the paragraph at the top of the screen, and how far down it stood.</summary>
/// <param name="Y">How far the page was scrolled, for pages without a usable paragraph.</param>
/// <param name="Height">How long the page was then.</param>
/// <param name="Nth">Which one, if several say the same.</param>
public sealed record ReadingSpot(double Y, double Height, string Tag = "", string Text = "", int Nth = 0, double Offset = 0)
{
    public bool IsValid => double.IsFinite(Y) && double.IsFinite(Height) && double.IsFinite(Offset) && Y >= 0 && Height >= 0 && Nth is >= 0 and < 10000 && Tag.Length <= 20 && Text.Length <= 200;
}

/// <summary>What the extension reports about a linked tab.</summary>
public enum ReadingChange
{
    /// <summary>Read long enough. A spot stays only if it is the same page.</summary>
    Learned,
    /// <summary>Saved by hand: page and spot together.</summary>
    Saved,
}

/// <summary>Compares addresses. The extension has the same rules in "adressen.js".</summary>
public static class PageAddress
{
    private const int MaxLength = 4000;

    public static bool IsWebsite(string url) =>
        url.Length <= MaxLength && Uri.TryCreate(url, UriKind.Absolute, out var address) && (address.Scheme == Uri.UriSchemeHttp || address.Scheme == Uri.UriSchemeHttps);

    public static string Domain(string url) => Uri.TryCreate(url, UriKind.Absolute, out var address) ? address.IdnHost.StartsWith("www.") ? address.IdnHost[4..] : address.IdnHost : "";

    public static bool IsSame(string a, string b) => Plain(a) is { } left && left == Plain(b);

    /// <summary>Protocol, name and port. Everything else may be somebody else's.</summary>
    public static bool IsSameSite(string a, string b) => IsWebsite(a) && IsWebsite(b) && new Uri(a).GetLeftPart(UriPartial.Authority) == new Uri(b).GetLeftPart(UriPartial.Authority);

    /// <summary>Without a position on the page and without what advertisements add. "#/…" is a page of its own.</summary>
    private static string? Plain(string url)
    {
        if (!IsWebsite(url)) return null;
        var address = new Uri(url);
        var query = string.Join('&', address.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries).Where(p => !IsTracking(p.Split('=')[0])));
        var route = address.Fragment.StartsWith("#/") || address.Fragment.StartsWith("#!") ? address.Fragment : "";
        return $"{address.GetLeftPart(UriPartial.Authority)}{address.AbsolutePath.TrimEnd('/')}?{query}{route.TrimEnd('/')}";
    }

    private static bool IsTracking(string name) => name.StartsWith("utm_", StringComparison.Ordinal) || name is "gclid" or "fbclid";
}

public sealed record BrowserTab(int Id, string Url, string Title, bool IsActive);

/// <summary>A window as the browser itself knows it. Its numbers are only valid until the browser is closed.</summary>
/// <param name="Link">Through which connection it was read: every profile of the browser has its own.</param>
/// <param name="Bounds">In the browser's own units, which are pixels divided by the scale of the monitor.</param>
/// <param name="State">Null if it fills the screen.</param>
/// <param name="Key">Which window of the desktop it is. Null if that is not certain.</param>
public sealed record BrowserWindow(string Link, int Id, PixelRect Bounds, WindowState? State, IReadOnlyList<BrowserTab> Tabs, WindowKey? Key = null);

/// <param name="IsOutdated">An extension from before version 13.3 answered. It has to be loaded again.</param>
public sealed record BrowserSnapshot(IReadOnlyList<BrowserWindow> Windows, bool IsOutdated = false)
{
    public BrowserWindow? Find(WindowKey key) => Windows.FirstOrDefault(w => w.Key == key);
}

/// <summary>Points to a tab that was just chosen.</summary>
public sealed record TabChoice(string Link, int Tab);

public enum PageResult
{
    Done,
    /// <summary>The page is there, but the extension is not, so nobody follows the reading.</summary>
    Unlinked,
    NoExtension,
    Outdated,
    /// <summary>Not certain which of the browser's windows it is.</summary>
    Unclear,
    Failed,
}

public enum LinkResult
{
    Done,
    /// <summary>The browser is asking the user for access to the site.</summary>
    NeedsAccess,
    Unreachable,
}

public static class Browser
{
    /// <summary>A Chrome window with tabs. Websites installed as an app have none.</summary>
    public static bool HasTabs(string appId) =>
        appId.StartsWith("chrome.exe|", StringComparison.OrdinalIgnoreCase) && !appId.Contains("_crx_", StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Which windows on the desktop the browser means. It doesn't know their handles. Certain is only: the same place
    /// and the same title and no other pair like it, or a place where only one stands. Never the title alone, the
    /// number of tabs or the order. Everything else stays open.
    /// </summary>
    public static IReadOnlyList<BrowserWindow> Assign(DesktopSnapshot desktop, IReadOnlyList<BrowserWindow> reported)
    {
        var free = desktop.Windows.Where(w => HasTabs(w.AppId)).ToList();
        var left = reported.ToList();
        var pairs = new Dictionary<BrowserWindow, WindowKey>(ReferenceEqualityComparer.Instance);
        var isEven = desktop.Monitors.Select(m => m.Scale).Distinct().Count() <= 1;
        Func<DesktopWindow, BrowserWindow, bool>[] rules =
        [
            (window, entry) => IsPlace(window, entry) && IsTitle(window, entry),
            (window, entry) => window.State != WindowState.Minimized && IsPlace(window, entry),
        ];
        foreach (var fits in rules)
        {
            // All of a round at once: what is unique must not depend on the order.
            var certain = (from entry in left
                           let fitting = free.Where(w => fits(w, entry)).ToList()
                           where fitting.Count == 1 && left.Count(o => fits(fitting[0], o)) == 1
                           select (entry, window: fitting[0])).ToList();
            foreach (var (entry, window) in certain)
            {
                pairs[entry] = window.Key;
                free.Remove(window);
                left.Remove(entry);
            }
        }
        return [.. reported.Select(entry => entry with { Key = pairs.GetValueOrDefault(entry) })];

        static bool IsTitle(DesktopWindow window, BrowserWindow entry)
        {
            var title = WindowTitle.WithoutApp(entry.Tabs.FirstOrDefault(t => t.IsActive)?.Title + " - Google Chrome", "Google Chrome");
            // Chrome may add something: "Lektion 4 – Audio wird wiedergegeben".
            return title != "" && window.Label.StartsWith(title, StringComparison.Ordinal);
        }

        bool IsPlace(DesktopWindow window, BrowserWindow entry)
        {
            if (entry.State is { } state ? state != window.State : window.State == WindowState.Minimized) return false;
            if (window.State == WindowState.Minimized) return true;
            var scale = Monitors.Containing(window.Frame, desktop.Monitors).Scale;
            // The browser counts the invisible border as part of the window.
            var near = 24 * scale;
            bool Near(double pixels, double units) => Math.Abs(pixels - units * scale) <= near;
            return Near(window.Frame.Width, entry.Bounds.Width) && Near(window.Frame.Height, entry.Bounds.Height)
                // With different scales the browser arranges the monitors in its own way.
                && (!isEven || Near(window.Frame.X, entry.Bounds.X) && Near(window.Frame.Y, entry.Bounds.Y));
        }
    }
}

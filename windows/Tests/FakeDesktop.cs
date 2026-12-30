global using WindowState = PersonalOS.Companion.Core.WindowState;
global using System.IO;
namespace PersonalOS.Companion.Tests;

/// <summary>A desk without real windows. It behaves like Windows as far as the rules need it.</summary>
public sealed class FakeDesktop(IReadOnlyList<MonitorInfo> monitors) : IDesktop
{
    private readonly Lock gate = new();
    private List<DesktopWindow> windows = [];
    private int next = 100;

    /// <summary>Daniel's desk: the main monitor in front, the second to the left of it, at negative X.</summary>
    public static readonly MonitorInfo Main = new(@"\\?\DISPLAY#MAIN#1&uid1", new(0, 0, 1920, 1200), new(0, 0, 1920, 1152), true);
    public static readonly MonitorInfo Left = new(@"\\?\DISPLAY#SIDE#1&uid2", new(-1920, 0, 1920, 1200), new(-1920, 0, 1920, 1200), false);

    public IReadOnlyList<MonitorInfo> Monitors { get; set; } = monitors;
    public bool IsUsable { get; set; } = true;
    /// <summary>What a window answers instead of moving.</summary>
    public Dictionary<WindowKey, MoveResult> Stubborn { get; } = [];
    public List<string> Log { get; } = [];
    public Action? BeforeChange { get; set; }
    /// <summary>What a window does once it was put somewhere, a single time.</summary>
    public Dictionary<WindowKey, Action> AfterPlacing { get; } = [];

    public static FakeDesktop WithTwoMonitors() => new([Left, Main]);

    /// <summary>Opens a window in front of all others.</summary>
    public WindowKey Open(string app, string title, PixelRect frame, WindowState state = WindowState.Normal, string? path = null, string? appId = null)
    {
        var id = next++;
        var key = new WindowKey(id, id, 1);
        var monitor = Core.Monitors.Containing(frame, Monitors);
        lock (gate) windows.Insert(0, new(key, appId ?? app.ToLowerInvariant(), app, path ?? $@"C:\Apps\{app}.exe", "Window", title, state, state == WindowState.Maximized ? monitor.WorkArea : frame, frame));
        return key;
    }

    /// <summary>What happens when an installed program is started, by its name.</summary>
    /// <summary>Projects by the name in the title.</summary>
    public Dictionary<string, string> Projects { get; } = [];
    public string? ProjectOf(string appId, string title) => Projects.GetValueOrDefault(title);
    /// <summary>Null as long as there is no extension.</summary>
    public Dictionary<WindowKey, List<BrowserTab>>? Tabs { get; set; }
    /// <summary>Browser windows that can't be told apart.</summary>
    public HashSet<WindowKey> Unclear { get; } = [];
    public bool HasOldExtension { get; set; }
    public List<(string What, WindowKey? Window, PageTarget Page, TabChoice? Tab)> Pages { get; } = [];
    public LinkResult LinkAnswer { get; set; }
    private int nextTab = 1;
    public BrowserTab Tab(string url, string title = "", bool isActive = false) => new(nextTab++, url, title, isActive);

    public BrowserSnapshot? ReadBrowser(DesktopSnapshot desktop) => HasOldExtension ? new([], true) : Tabs is null ? null
        : new([.. Tabs.Where(t => desktop.Find(t.Key) is not null).Select(t => new BrowserWindow("Profil", (int)t.Key.Handle, default, WindowState.Normal, [.. t.Value], Unclear.Contains(t.Key) ? null : t.Key))]);

    /// <summary>Behaves like the extension.</summary>
    public PageResult ShowPage(WindowKey window, PageTarget page, bool isFresh)
    {
        if (ReadBrowser(Read()) is not { } browser) return PageResult.NoExtension;
        if (browser.IsOutdated) return PageResult.Outdated;
        if (browser.Find(window) is null) return PageResult.Unclear;
        Pages.Add(("show", window, page, null));
        var tabs = Tabs![window];
        if (!tabs.Any(t => PageAddress.IsSame(t.Url, page.Url))) tabs.Add(Tab(page.Url, page.Title));
        var shown = tabs.First(t => PageAddress.IsSame(t.Url, page.Url)).Id;
        Tabs[window] = [.. tabs.Select(t => t with { IsActive = t.Id == shown })];
        return PageResult.Done;
    }

    public LinkResult LinkPage(PageTarget page, TabChoice? tab)
    {
        Pages.Add(("link", null, page, tab));
        return LinkAnswer;
    }

    public IReadOnlyList<PageTarget> KeptPages { get; private set; } = [];
    public void KeepPages(IReadOnlyList<PageTarget> pages) => KeptPages = pages;
    /// <summary>What was asked for, in this order.</summary>
    public List<WindowContent?> Opened { get; } = [];
    public Dictionary<string, Action> Programs { get; } = [];
    public bool CanOpen(SavedWindow window) => Programs.ContainsKey(window.AppName);
    public bool Open(SavedWindow window)
    {
        lock (gate) Log.Add($"open {window.AppName}");
        Opened.Add(window.Content);
        Programs[window.AppName]();
        return true;
    }

    /// <summary>What a user does by hand.</summary>
    public void Close(WindowKey key) { lock (gate) windows = [.. windows.Where(w => w.Key != key)]; }
    public void Rename(WindowKey key, string title) => Change(key, w => w with { Title = title });
    public void Drag(WindowKey key, PixelRect frame, WindowState state = WindowState.Normal) => Change(key, w => w with { State = state, Frame = frame, NormalFrame = frame });

    /// <summary>All windows get new handles, as after signing in again.</summary>
    public void Reboot() => windows = [.. windows.Select(w => w with { Key = new(next, next++, 2) })];

    public DesktopWindow this[WindowKey key] => windows.First(w => w.Key == key);
    public DesktopSnapshot Read() { lock (gate) return new(Monitors, [.. windows]); }

    public MoveResult Place(WindowKey key, PixelRect frame, bool maximized) => Move(key, "place", w => w with
    {
        State = maximized ? WindowState.Maximized : WindowState.Normal, NormalFrame = frame, ReturnsMaximized = false,
        Frame = maximized ? Core.Monitors.Containing(frame, Monitors).WorkArea : frame,
    });

    public MoveResult Minimize(WindowKey key) => Move(key, "minimize", w => w with { State = WindowState.Minimized, Frame = w.NormalFrame, ReturnsMaximized = w.State == WindowState.Maximized });

    public MoveResult Minimize(WindowKey key, PixelRect normalFrame, bool returnsMaximized) =>
        Move(key, "minimize", w => w with { State = WindowState.Minimized, Frame = normalFrame, NormalFrame = normalFrame, ReturnsMaximized = returnsMaximized });

    public void Stack(IReadOnlyList<WindowKey> frontToBack)
    {
        lock (gate) windows = [.. frontToBack.Select(k => windows.First(w => w.Key == k)), .. windows.Where(w => !frontToBack.Contains(w.Key))];
    }

    private MoveResult Move(WindowKey key, string what, Func<DesktopWindow, DesktopWindow> change)
    {
        BeforeChange?.Invoke();
        Action? act;
        lock (gate)
        {
            if (windows.All(w => w.Key != key)) return MoveResult.Gone;
            if (Stubborn.TryGetValue(key, out var result)) return result;
            Log.Add($"{what} {windows.First(w => w.Key == key).AppName}");
            Change(key, change);
            AfterPlacing.Remove(key, out act);
        }
        act?.Invoke();
        return MoveResult.Done;
    }

    private void Change(WindowKey key, Func<DesktopWindow, DesktopWindow> change) => windows = [.. windows.Select(w => w.Key == key ? change(w) : w)];
}

/// <summary>A folder that is gone after the test.</summary>
public sealed class TemporaryFolder : IDisposable
{
    public string Path { get; } = Directory.CreateTempSubdirectory("personal-os-test-").FullName;
    public Store Store => new(Path);
    public void Dispose() => Directory.Delete(Path, true);
}

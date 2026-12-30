namespace PersonalOS.Companion.Core;

public enum WindowState { Normal, Maximized, Minimized }

/// <summary>Tells one open window from all others. Handles are reused, so the process counts too.</summary>
public sealed record WindowKey(long Handle, int ProcessId, long ProcessStart);

/// <summary>An open window that the companion may arrange.</summary>
/// <param name="AppId">Identifies the program, for matching. Stays on this PC.</param>
/// <param name="AppPath">For the symbol. Stays on this PC.</param>
/// <param name="Frame">What is seen of it, without the invisible border Windows adds.</param>
/// <param name="NormalFrame">Where it stands when it is neither maximized nor minimized.</param>
/// <param name="ReturnsMaximized">A minimized window that was maximized before.</param>
/// <param name="IsProtected">Runs as administrator. Windows doesn't let others move it.</param>
public sealed record DesktopWindow(
    WindowKey Key, string AppId, string AppName, string AppPath, string ClassName, string Title,
    WindowState State, PixelRect Frame, PixelRect NormalFrame,
    bool ReturnsMaximized = false, bool IsProtected = false)
{
    /// <summary>The title without the program's name, which stands beside it anyway.</summary>
    public string Label => WindowTitle.WithoutApp(Title, AppName);
}

/// <summary>Everything the companion can see. Windows are ordered from front to back.</summary>
public sealed record DesktopSnapshot(IReadOnlyList<MonitorInfo> Monitors, IReadOnlyList<DesktopWindow> Windows)
{
    public DesktopWindow? Find(WindowKey key) => Windows.FirstOrDefault(w => w.Key == key);
}

public enum MoveResult
{
    Done,
    /// <summary>Closed in the meantime.</summary>
    Gone,
    NotResponding,
    /// <summary>Runs as administrator.</summary>
    Refused,
    /// <summary>The program insists on another place or size.</summary>
    Elsewhere,
}

/// <summary>
/// The only way to touch windows. It can open a program, but not close anything, end a program or control playback.
/// </summary>
public interface IDesktop
{
    /// <summary>False while the PC is locked or nobody is signed in at the screen.</summary>
    bool IsUsable { get; }

    DesktopSnapshot Read();

    /// <summary>Shows a window at a place, without giving it the keyboard. A maximized one gets the place as its normal position.</summary>
    MoveResult Place(WindowKey window, PixelRect frame, bool maximized);

    MoveResult Minimize(WindowKey window);

    /// <summary>Minimizes a window that should later return to a certain place.</summary>
    MoveResult Minimize(WindowKey window, PixelRect normalFrame, bool returnsMaximized);

    /// <summary>Puts windows on top of each other, the first one in front.</summary>
    void Stack(IReadOnlyList<WindowKey> frontToBack);

    /// <summary>The project an editor window shows, as its URI. Null for all other windows.</summary>
    string? ProjectOf(string appId, string title);

    /// <summary>The windows and tabs of the browser.</summary>
    /// <returns>Null if the browser doesn't tell: it is closed or has no extension.</returns>
    BrowserSnapshot? ReadBrowser(DesktopSnapshot desktop);

    /// <summary>
    /// Brings a page to the front in a certain browser window: the tab that shows it already, or a new one. Other
    /// tabs stay as they are.
    /// </summary>
    /// <param name="isFresh">The browser was just started and may need a moment.</param>
    PageResult ShowPage(WindowKey window, PageTarget page, bool isFresh);

    /// <summary>Lets the chosen tab follow the reading.</summary>
    /// <param name="tab">Null if none was chosen. Then only the access to the site is settled.</param>
    LinkResult LinkPage(PageTarget page, TabChoice? tab);

    /// <summary>Tells the browser which courses there are. Tabs of all others are let go.</summary>
    void KeepPages(IReadOnlyList<PageTarget> pages);

    /// <summary>Whether the program of a saved window is still installed.</summary>
    bool CanOpen(SavedWindow window);

    /// <summary>Opens the program of a saved window, with the same project or tabs. Its window appears some time later, or never.</summary>
    /// <returns>False if it could not be started.</returns>
    bool Open(SavedWindow window);
}

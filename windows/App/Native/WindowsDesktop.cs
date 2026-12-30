using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

namespace PersonalOS.Companion.Native;

/// <summary>The real desktop. Every place is given in physical pixels.</summary>
/// <param name="only">Limits everything to certain windows. Tests use it to leave all others alone.</param>
public sealed class WindowsDesktop(Func<DesktopWindow, bool>? only = null) : IDesktop
{
    private const int StyleIndex = -16, ExtendedStyleIndex = -20;
    private const long MinimizeBox = 0x20000, ToolWindow = 0x80, AppWindow = 0x40000, NoActivate = 0x8000000, Transparent = 0x20;
    private const int ShowNoActivate = 4, ShowMaximized = 3, ShowMinimizedNoActivate = 7;
    private const int AsyncPlacement = 4, RestoreToMaximized = 2;
    private const uint NoSize = 1, NoMove = 2, NoZOrder = 4, NoActivation = 0x10, AsyncPosition = 0x4000, NoOwnerZOrder = 0x200;
    private const int AccessDenied = 5;

    /// <summary>The taskbar, the wallpaper, the start menu and the like.</summary>
    private static readonly HashSet<string> SystemClasses =
    [
        "Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "Windows.UI.Core.CoreWindow", "XamlExplorerHostIslandWindow",
        "TopLevelWindowForOverflowXamlIsland", "NotifyIconOverflowWindow", "ForegroundStaging", "MultitaskingViewFrame",
    ];

    public bool IsUsable
    {
        get
        {
            var input = Win32.OpenInputDesktop(0, false, 1);
            if (input == 0) return false;
            try
            {
                var name = new StringBuilder(64);
                return Win32.GetUserObjectInformation(input, 2, name, name.Capacity * 2, out _) && name.ToString() == "Default";
            }
            finally { Win32.CloseDesktop(input); }
        }
    }

    // MARK: Reading

    public DesktopSnapshot Read()
    {
        var windows = new List<DesktopWindow>();
        var processes = new Dictionary<int, ProcessInfo?>();
        // From front to back.
        Win32.EnumWindows((window, _) =>
        {
            if (Describe(window, processes) is { } found && only?.Invoke(found) != false) windows.Add(found);
            return true;
        }, 0);
        return new(ReadMonitors(), windows);
    }

    public static IReadOnlyList<MonitorInfo> ReadMonitors()
    {
        var monitors = new List<MonitorInfo>();
        Win32.EnumDisplayMonitors(0, 0, (nint monitor, nint _, ref Win32.Rect _, nint _) =>
        {
            var info = new Win32.MonitorInfoEx { Size = Marshal.SizeOf<Win32.MonitorInfoEx>() };
            if (!Win32.GetMonitorInfo(monitor, ref info)) return true;
            var scale = Win32.GetDpiForMonitor(monitor, 0, out var dpi, out var _) == 0 ? dpi / 96.0 : 1;
            var id = DevicePath(info.Device);
            if (monitors.Any(m => m.Id == id)) id = info.Device;
            monitors.Add(new(id, info.Bounds.Pixels, info.Work.Pixels, (info.Flags & 1) != 0, scale));
            return true;
        }, 0);
        return Monitors.InOrder(monitors);
    }

    /// <summary>The monitor's own path. The display number changes with every reconnection.</summary>
    private static string DevicePath(string display)
    {
        for (var index = 0; ; index++)
        {
            var device = new Win32.DisplayDevice { Size = Marshal.SizeOf<Win32.DisplayDevice>() };
            if (!Win32.EnumDisplayDevices(display, index, ref device, 1)) return display;
            if ((device.Flags & 1) != 0 && device.Id != "") return device.Id;
        }
    }

    private static DesktopWindow? Describe(nint window, Dictionary<int, ProcessInfo?> processes)
    {
        if (!Win32.IsWindowVisible(window)) return null;
        var style = (long)Win32.GetWindowLong(window, StyleIndex);
        var extended = (long)Win32.GetWindowLong(window, ExtendedStyleIndex);
        var isApp = (extended & AppWindow) != 0;
        if ((style & MinimizeBox) == 0 || (extended & (ToolWindow | NoActivate | Transparent)) != 0) return null;
        if (!isApp && Win32.GetWindow(window, 4) != 0) return null;
        // Hidden by the system: on another virtual desktop, or an app that only sleeps.
        if (Win32.DwmGetWindowAttribute(window, 14, out int cloaked, 4) == 0 && cloaked != 0) return null;
        var className = Win32.ClassName(window);
        if (SystemClasses.Contains(className)) return null;
        var title = Win32.Title(window);
        if (string.IsNullOrWhiteSpace(title)) return null;

        Win32.GetWindowThreadProcessId(window, out var id);
        if (id == Environment.ProcessId) return null;
        if (!processes.TryGetValue(id, out var process)) processes[id] = process = ProcessInfo.Read(id);
        if (process is null || Frames.Read(window) is not { } frames) return null;

        var windowApp = Win32.WindowAppId(window);
        // Apps from the Store share one frame process. Their window names the app.
        var package = process.PackageApp != "" ? process.PackageApp : className == "ApplicationFrameWindow" ? windowApp : "";
        var path = package != "" ? $@"shell:AppsFolder\{package}" : process.Path;
        var app = package != "" ? package : $"{System.IO.Path.GetFileName(process.Path)}|{windowApp}";
        return new(new(window, process.Id, process.Start), app.ToLowerInvariant(), ProcessInfo.NameOf(path), path, className, title,
            frames.State, frames.Visible, frames.Normal, frames.ReturnsMaximized, process.IsElevated);
    }

    /// <param name="Visible">What is seen. For a minimized window its normal position.</param>
    /// <param name="Outer">With the invisible border.</param>
    /// <param name="Normal">
    /// For a normal window what is seen, otherwise with the border: how wide it will be isn't known before.
    /// <see cref="Place"/> and <see cref="Minimize(WindowKey, PixelRect, bool)"/> read it the same way.
    /// </param>
    private sealed record Frames(WindowState State, PixelRect Visible, PixelRect Outer, PixelRect Normal, bool ReturnsMaximized)
    {
        public static Frames? Read(nint window)
        {
            var placement = new Win32.Placement { Length = Marshal.SizeOf<Win32.Placement>() };
            if (!Win32.GetWindowPlacement(window, ref placement) || !Win32.GetWindowRect(window, out var rect)) return null;
            var outer = rect.Pixels;
            var normal = placement.Normal.Pixels;
            var offset = WorkspaceOffset(normal);
            normal = normal with { X = normal.X + offset.X, Y = normal.Y + offset.Y };
            if (Win32.IsIconic(window)) return new(WindowState.Minimized, normal, outer, normal, (placement.Flags & RestoreToMaximized) != 0);
            var visible = Win32.DwmGetWindowAttribute(window, 9, out Win32.Rect seen, Marshal.SizeOf<Win32.Rect>()) == 0 && !seen.Pixels.IsEmpty ? seen.Pixels : outer;
            if (visible.IsEmpty) return null;
            return Win32.IsZoomed(window)
                ? new(WindowState.Maximized, visible, outer, normal, false)
                : new(WindowState.Normal, visible, outer, visible, false);
        }
    }

    /// <summary>Windows counts normal positions from the work area. Only a taskbar at the top or left makes a difference.</summary>
    private static Win32.Point WorkspaceOffset(PixelRect rect)
    {
        var native = Win32.Rect.Of(rect);
        var info = new Win32.MonitorInfoEx { Size = Marshal.SizeOf<Win32.MonitorInfoEx>() };
        if (!Win32.GetMonitorInfo(Win32.MonitorFromRect(ref native, 2), ref info)) return default;
        return new() { X = info.Work.Left - info.Bounds.Left, Y = info.Work.Top - info.Bounds.Top };
    }

    // MARK: Moving

    public MoveResult Place(WindowKey key, PixelRect frame, bool maximized)
    {
        if (Obstacle(key) is { } obstacle) return obstacle;
        var window = (nint)key.Handle;
        return maximized ? Maximize(window, frame) : PlaceNormal(window, frame);
    }

    private static MoveResult Maximize(nint window, PixelRect normal)
    {
        var monitor = Monitors.Containing(normal, ReadMonitors());
        bool IsThere() => Frames.Read(window) is { State: WindowState.Maximized } now && Monitors.Containing(now.Visible, ReadMonitors()).Id == monitor.Id;

        if (IsThere())
        {
            // Already where it belongs. Only the position it returns to may differ.
            if (Frames.Read(window)!.Normal != normal) SetPlacement(window, normal, ShowMaximized, 0);
            return Settled(IsThere) ? MoveResult.Done : Failure(window);
        }
        // A maximized window ignores another monitor, so it becomes a normal one there first.
        if (!SetPlacement(window, normal, ShowNoActivate, 0)) return Refusal();
        Settled(() => Frames.Read(window) is { State: WindowState.Normal } now && Monitors.Containing(now.Outer, ReadMonitors()).Id == monitor.Id);
        Win32.ShowWindowAsync(window, ShowMaximized);
        return Settled(IsThere) ? MoveResult.Done : Failure(window);
    }

    private static MoveResult PlaceNormal(nint window, PixelRect frame)
    {
        if (Frames.Read(window) is not { } start) return MoveResult.Gone;
        if (start.State != WindowState.Normal)
        {
            if (!SetPlacement(window, frame, ShowNoActivate, 0)) return Refusal();
            if (!Settled(() => Frames.Read(window) is { State: WindowState.Normal })) return Failure(window);
        }
        // The border is only known once the window stands on its monitor, and a program may resize itself
        // when the scale changes. Hence more than one attempt.
        for (var attempt = 0; attempt < 5; attempt++)
        {
            if (Frames.Read(window) is not { } now) return MoveResult.Gone;
            if (now.Visible.Distance(frame) <= 1)
            {
                // Just after a window appears, Windows doesn't know its border yet and reports it as part of it.
                Thread.Sleep(start.State == WindowState.Normal ? 40 : 120);
                if (Frames.Read(window)?.Visible.Distance(frame) <= 1) return MoveResult.Done;
                continue;
            }
            var outer = PixelRect.FromEdges(
                frame.X - (now.Visible.X - now.Outer.X), frame.Y - (now.Visible.Y - now.Outer.Y),
                frame.Right + (now.Outer.Right - now.Visible.Right), frame.Bottom + (now.Outer.Bottom - now.Visible.Bottom));
            if (!SetPosition(window, outer)) return Refusal();
            Settled(() => Frames.Read(window) is { } then && then.Visible.Distance(frame) <= 1, 220);
        }
        if (Frames.Read(window) is not { } end) return MoveResult.Gone;
        // Too large for its place because of a minimum size: at least nothing stands outside.
        var area = Monitors.Containing(frame, ReadMonitors()).WorkArea;
        if (end.Visible.Inside(area) is var inside && inside != end.Visible && frame.Inside(area) == frame)
        {
            SetPosition(window, end.Outer with { X = end.Outer.X + inside.X - end.Visible.X, Y = end.Outer.Y + inside.Y - end.Visible.Y });
            Settled(() => Frames.Read(window)?.Visible.Inside(area) == Frames.Read(window)?.Visible, 220);
            end = Frames.Read(window) ?? end;
        }
        // Terminals grow in whole characters. That still counts.
        var isClose = Math.Abs(end.Visible.X - frame.X) <= 8 && Math.Abs(end.Visible.Y - frame.Y) <= 8
            && Math.Abs(end.Visible.Width - frame.Width) <= 40 && Math.Abs(end.Visible.Height - frame.Height) <= 40;
        return isClose ? MoveResult.Done : Failure(window);
    }

    public MoveResult Minimize(WindowKey key)
    {
        if (Obstacle(key) is { } obstacle) return obstacle;
        var window = (nint)key.Handle;
        if (Win32.IsIconic(window)) return MoveResult.Done;
        Win32.ShowWindowAsync(window, ShowMinimizedNoActivate);
        return Settled(() => Win32.IsIconic(window)) ? MoveResult.Done : Failure(window);
    }

    public MoveResult Minimize(WindowKey key, PixelRect normalFrame, bool returnsMaximized)
    {
        if (Obstacle(key) is { } obstacle) return obstacle;
        var window = (nint)key.Handle;
        if (!SetPlacement(window, normalFrame, ShowMinimizedNoActivate, returnsMaximized ? RestoreToMaximized : 0)) return Refusal();
        return Settled(() => Win32.IsIconic(window)) ? MoveResult.Done : Failure(window);
    }

    public void Stack(IReadOnlyList<WindowKey> frontToBack)
    {
        nint above = 0;
        foreach (var key in frontToBack)
        {
            if (Obstacle(key) is not null) continue;
            Win32.SetWindowPos((nint)key.Handle, above, 0, 0, 0, 0, NoMove | NoSize | NoActivation | NoOwnerZOrder);
            above = (nint)key.Handle;
        }
    }

    public string? ProjectOf(string appId, string title) => Projects.IsEditor(appId) ? Projects.OfCode.Find(title) : null;

    public BrowserSnapshot? ReadBrowser(DesktopSnapshot desktop) => ChromeLink.Read(desktop);

    public PageResult ShowPage(WindowKey window, PageTarget page, bool isFresh)
    {
        if (!PageAddress.IsWebsite(page.Url)) return PageResult.Failed;
        var clock = Stopwatch.StartNew();
        while (true)
        {
            var now = Read();
            if (now.Find(window) is not { } there) return PageResult.Failed;
            var browser = ChromeLink.Read(now);
            if (browser?.Find(window) is { } found) return ChromeLink.Show(found, page, isFresh) ? PageResult.Done : PageResult.Failed;
            // The browser learns a little later than Windows that its window has moved.
            if (clock.ElapsedMilliseconds < (browser is null ? 600 : 2500))
            {
                Thread.Sleep(150);
                continue;
            }
            if (browser is not null) return browser.IsOutdated ? PageResult.Outdated : PageResult.Unclear;
            // Without the extension only the first moment is certain: the one window of a browser that was just started.
            if (!isFresh || now.Windows.Count(w => Browser.HasTabs(w.AppId)) != 1 || !Programs.OpenPage(there, page.Url)) return PageResult.NoExtension;
            return page.Kind == PageKind.Course ? PageResult.Unlinked : PageResult.Done;
        }
    }

    public LinkResult LinkPage(PageTarget page, TabChoice? tab) => ChromeLink.Link(page, tab);

    public void KeepPages(IReadOnlyList<PageTarget> pages) => ChromeLink.Keep(pages);

    public bool CanOpen(SavedWindow window) => Programs.CanOpen(window);

    public bool Open(SavedWindow window) => Programs.Open(window);

    /// <summary>Gives the keyboard to a window, for the moment after the panel has closed.</summary>
    public static void Focus(WindowKey key)
    {
        if (Obstacle(key) is null) Win32.SetForegroundWindow((nint)key.Handle);
    }

    private static MoveResult? Obstacle(WindowKey key) =>
        !IsSame(key) ? MoveResult.Gone
        : ProcessInfo.Read(key.ProcessId) is { IsElevated: true } ? MoveResult.Refused
        : !Responds((nint)key.Handle) ? MoveResult.NotResponding
        : null;

    /// <summary>Windows itself only calls a program hung after five seconds. Until then it would hold us up as well.</summary>
    private static bool Responds(nint window) => Win32.SendMessageTimeout(window, 0, 0, 0, 2, 800, out _) != 0;

    /// <summary>Whether the handle still belongs to the window it was given for.</summary>
    private static bool IsSame(WindowKey key)
    {
        if (!Win32.IsWindow((nint)key.Handle)) return false;
        Win32.GetWindowThreadProcessId((nint)key.Handle, out var id);
        return id == key.ProcessId && ProcessInfo.Read(id)?.Start == key.ProcessStart;
    }

    private static bool SetPlacement(nint window, PixelRect normal, int command, int flags)
    {
        var offset = WorkspaceOffset(normal);
        var placement = new Win32.Placement
        {
            Length = Marshal.SizeOf<Win32.Placement>(), Flags = flags | AsyncPlacement, ShowCommand = command,
            Min = new() { X = -1, Y = -1 }, Max = new() { X = -1, Y = -1 },
            Normal = Win32.Rect.Of(normal with { X = normal.X - offset.X, Y = normal.Y - offset.Y }),
        };
        return Win32.SetWindowPlacement(window, ref placement);
    }

    private static bool SetPosition(nint window, PixelRect outer) =>
        Win32.SetWindowPos(window, 0, outer.X, outer.Y, outer.Width, outer.Height, NoZOrder | NoActivation | AsyncPosition | NoOwnerZOrder);

    private static MoveResult Refusal() => Marshal.GetLastWin32Error() == AccessDenied ? MoveResult.Refused : MoveResult.Elsewhere;

    private static MoveResult Failure(nint window) =>
        !Win32.IsWindow(window) ? MoveResult.Gone : !Responds(window) ? MoveResult.NotResponding : MoveResult.Elsewhere;

    /// <summary>Programs move their windows themselves, a moment after being asked.</summary>
    private static bool Settled(Func<bool> isDone, int limit = 1500)
    {
        var clock = Stopwatch.StartNew();
        while (!isDone())
        {
            if (clock.ElapsedMilliseconds > limit) return false;
            Thread.Sleep(8);
        }
        return true;
    }
}

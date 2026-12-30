using System.Runtime.InteropServices;
using System.Text;

namespace PersonalOS.Companion.Native;

/// <summary>The parts of Windows the companion uses. Closing windows and ending programs are deliberately not among them.</summary>
internal static partial class Win32
{
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect
    {
        public int Left, Top, Right, Bottom;
        public readonly PixelRect Pixels => PixelRect.FromEdges(Left, Top, Right, Bottom);
        public static Rect Of(PixelRect r) => new() { Left = r.X, Top = r.Y, Right = r.Right, Bottom = r.Bottom };
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct Point { public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct Placement
    {
        public int Length, Flags, ShowCommand;
        public Point Min, Max;
        public Rect Normal;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct MonitorInfoEx
    {
        public int Size;
        public Rect Bounds, Work;
        public int Flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Device;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DisplayDevice
    {
        public int Size;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Text;
        public int Flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Id;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Key;
    }

    public delegate bool EnumWindowsCallback(nint window, nint parameter);
    public delegate bool EnumMonitorsCallback(nint monitor, nint context, ref Rect rect, nint parameter);

    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsCallback callback, nint parameter);
    [DllImport("user32.dll")] public static extern bool EnumDisplayMonitors(nint context, nint clip, EnumMonitorsCallback callback, nint parameter);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetMonitorInfoW")] public static extern bool GetMonitorInfo(nint monitor, ref MonitorInfoEx info);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "EnumDisplayDevicesW")] public static extern bool EnumDisplayDevices(string? device, int index, ref DisplayDevice result, int flags);
    [DllImport("user32.dll")] public static extern nint MonitorFromRect(ref Rect rect, int flags);
    [DllImport("shcore.dll")] public static extern int GetDpiForMonitor(nint monitor, int type, out uint x, out uint y);

    [DllImport("user32.dll")] public static extern bool IsWindow(nint window);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(nint window);
    [DllImport("user32.dll")] public static extern bool IsIconic(nint window);
    [DllImport("user32.dll")] public static extern bool IsZoomed(nint window);
    [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW")] public static extern nint SendMessageTimeout(nint window, uint message, nint first, nint second, uint flags, uint milliseconds, out nint result);
    [DllImport("user32.dll")] public static extern nint GetWindow(nint window, int relation);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern nint GetWindowLong(nint window, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] public static extern nint SetWindowLong(nint window, int index, nint value);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetWindowTextW")] public static extern int GetWindowText(nint window, StringBuilder text, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetClassNameW")] public static extern int GetClassName(nint window, StringBuilder text, int max);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(nint window, out Rect rect);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool GetWindowPlacement(nint window, ref Placement placement);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool SetWindowPlacement(nint window, ref Placement placement);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(nint window, int command);
    [DllImport("user32.dll")] public static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(nint window, out int process);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(nint window, int attribute, out Rect value, int size);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(nint window, int attribute, out int value, int size);

    [DllImport("user32.dll")] public static extern nint OpenInputDesktop(int flags, bool inherit, uint access);
    [DllImport("user32.dll")] public static extern bool CloseDesktop(nint desktop);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "GetUserObjectInformationW")] public static extern bool GetUserObjectInformation(nint target, int index, StringBuilder text, int size, out int needed);

    [DllImport("kernel32.dll")] public static extern nint OpenProcess(int access, bool inherit, int process);
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(nint handle);
    [DllImport("kernel32.dll")] public static extern bool GetProcessTimes(nint process, out long created, out long ended, out long kernel, out long user);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, EntryPoint = "QueryFullProcessImageNameW")] public static extern bool QueryFullProcessImageName(nint process, int flags, StringBuilder text, ref int size);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern int GetApplicationUserModelId(nint process, ref int length, StringBuilder? id);
    [DllImport("advapi32.dll")] public static extern bool OpenProcessToken(nint process, int access, out nint token);
    [DllImport("advapi32.dll")] public static extern bool GetTokenInformation(nint token, int kind, out int value, int size, out int needed);
    [DllImport("gdi32.dll")] public static extern bool DeleteObject(nint handle);

    // MARK: Shell

    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct PropertyKey(Guid format, int id) { public Guid Format = format; public int Id = id; }

    [StructLayout(LayoutKind.Sequential)]
    public struct PropVariant { public ushort Type; public ushort R1, R2, R3; public nint Pointer; public nint More; }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPropertyStore
    {
        void GetCount(out uint count);
        void GetAt(uint index, out PropertyKey key);
        void GetValue(ref PropertyKey key, out PropVariant value);
    }

    [ComImport, Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItem
    {
        void BindToHandler(nint context, ref Guid handler, ref Guid type, out nint result);
        void GetParent(out IShellItem parent);
        void GetDisplayName(uint kind, out nint name);
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct Size { public int Width, Height; }

    [ComImport, Guid("BCC18B79-BA16-442F-80C4-8A59C30C463B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItemImageFactory
    {
        [PreserveSig] int GetImage(Size size, int flags, out nint bitmap);
    }

    [DllImport("shell32.dll")] public static extern int SHGetPropertyStoreForWindow(nint window, ref Guid type, out IPropertyStore? store);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SHCreateItemFromParsingName(string path, nint context, ref Guid type, [MarshalAs(UnmanagedType.IUnknown)] out object? item);
    [DllImport("ole32.dll")] public static extern int PropVariantClear(ref PropVariant value);

    public static string ClassName(nint window)
    {
        var text = new StringBuilder(256);
        GetClassName(window, text, text.Capacity);
        return text.ToString();
    }

    public static string Title(nint window)
    {
        var text = new StringBuilder(512);
        GetWindowText(window, text, text.Capacity);
        return text.ToString();
    }

    /// <summary>The ID some programs give their windows, such as a browser's profiles and installed sites.</summary>
    public static string WindowAppId(nint window)
    {
        var type = typeof(IPropertyStore).GUID;
        if (SHGetPropertyStoreForWindow(window, ref type, out var store) != 0 || store is null) return "";
        try
        {
            var key = new PropertyKey(new("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), 5);
            store.GetValue(ref key, out var value);
            var text = value.Type == 31 ? Marshal.PtrToStringUni(value.Pointer) : null;
            PropVariantClear(ref value);
            return text ?? "";
        }
        catch (COMException) { return ""; }
        finally { Marshal.ReleaseComObject(store); }
    }

    public static string? ShellName(string path)
    {
        var type = typeof(IShellItem).GUID;
        if (SHCreateItemFromParsingName(path, 0, ref type, out var item) != 0 || item is null) return null;
        try
        {
            ((IShellItem)item).GetDisplayName(0, out var name);
            var text = Marshal.PtrToStringUni(name);
            Marshal.FreeCoTaskMem(name);
            return text;
        }
        catch (COMException) { return null; }
        finally { Marshal.ReleaseComObject(item); }
    }
}

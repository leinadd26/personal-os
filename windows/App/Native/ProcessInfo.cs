using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Text;

namespace PersonalOS.Companion.Native;

/// <summary>What Windows tells about the program behind a window, without any special rights.</summary>
/// <param name="PackageApp">The ID of an app from the Store, otherwise empty.</param>
internal sealed record ProcessInfo(int Id, long Start, string Path, string PackageApp, bool IsElevated)
{
    private const int QueryLimited = 0x1000;
    private static readonly ConcurrentDictionary<string, string> Names = new();

    public static ProcessInfo? Read(int id)
    {
        var process = Win32.OpenProcess(QueryLimited, false, id);
        if (process == 0) return null;
        try
        {
            if (!Win32.GetProcessTimes(process, out var start, out _, out _, out _)) return null;
            var path = new StringBuilder(1024);
            var size = path.Capacity;
            if (!Win32.QueryFullProcessImageName(process, 0, path, ref size)) return null;
            var length = 256;
            var package = new StringBuilder(length);
            var hasPackage = Win32.GetApplicationUserModelId(process, ref length, package) == 0;
            return new(id, start, path.ToString(), hasPackage ? package.ToString() : "", IsHigher(process));
        }
        finally { Win32.CloseHandle(process); }
    }

    /// <summary>Asking an administrator's program for its token is refused, which is an answer as well.</summary>
    private static bool IsHigher(nint process)
    {
        if (Environment.IsPrivilegedProcess) return false;
        if (!Win32.OpenProcessToken(process, 8, out var token)) return true;
        try { return Win32.GetTokenInformation(token, 20, out var elevated, 4, out _) && elevated != 0; }
        finally { Win32.CloseHandle(token); }
    }

    /// <summary>The name people know, such as "Google Chrome".</summary>
    public static string NameOf(string path) => Names.GetOrAdd(path, static path =>
    {
        if (path.StartsWith("shell:", StringComparison.Ordinal)) return Win32.ShellName(path) ?? "App";
        try
        {
            if (FileVersionInfo.GetVersionInfo(path).FileDescription?.Trim() is { Length: > 0 } name) return name;
        }
        catch (IOException) { }
        return System.IO.Path.GetFileNameWithoutExtension(path);
    });
}

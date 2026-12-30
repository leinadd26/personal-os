using System.ComponentModel;
using System.Diagnostics;
using System.IO;

namespace PersonalOS.Companion.Native;

/// <summary>
/// Opens the program behind a saved window, as a click on its symbol would. Only what stood on this desktop when the
/// workspace was saved, never with arguments from outside and never as administrator.
/// </summary>
internal static class Programs
{
    private const string Store = @"shell:AppsFolder\";

    public static bool CanOpen(SavedWindow window) => Find(window) is not null;

    public static bool Open(SavedWindow window)
    {
        if (Find(window) is not { } place) return false;
        var start = place.StartsWith(Store, StringComparison.Ordinal)
            ? new ProcessStartInfo("explorer.exe") { ArgumentList = { place } }
            : new ProcessStartInfo(place) { WorkingDirectory = Path.GetDirectoryName(place)! };
        // Not through the shell: a program that wants administrator rights is refused then instead of asking for them.
        start.UseShellExecute = false;
        // Would turn VS Code and its relatives into a bare script runner.
        start.Environment.Remove("ELECTRON_RUN_AS_NODE");
        try
        {
            Process.Start(start)?.Dispose();
            return true;
        }
        catch (Exception error) when (error is Win32Exception or IOException or InvalidOperationException) { return false; }
    }

    private static string? Find(SavedWindow window)
    {
        if (window.AppPath.StartsWith(Store, StringComparison.Ordinal)) return Win32.ShellName(window.AppPath) is null ? null : window.AppPath;
        // A website installed as an app runs in the browser. The browser alone would be something else.
        if (window.AppId.Split('|', 2) is [_, var app] && app.Contains("_crx_", StringComparison.OrdinalIgnoreCase))
            return Win32.ShellName(Store + app) is null ? null : Store + app;
        if (File.Exists(window.AppPath)) return window.AppPath;
        return Updated(window.AppPath);
    }

    /// <summary>Discord, Slack and others live in "app-1.2.3" and move to a new folder with every update.</summary>
    private static string? Updated(string path)
    {
        try
        {
            if (Directory.GetParent(path) is not { Parent: { Exists: true } home } old || !old.Name.StartsWith("app-", StringComparison.OrdinalIgnoreCase)) return null;
            return home.EnumerateDirectories("app-*").OrderByDescending(d => d.LastWriteTimeUtc).Select(d => Path.Combine(d.FullName, Path.GetFileName(path))).FirstOrDefault(File.Exists);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException) { return null; }
    }
}

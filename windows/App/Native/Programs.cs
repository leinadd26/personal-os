using System.ComponentModel;
using System.Diagnostics;
using System.IO;

namespace PersonalOS.Companion.Native;

/// <summary>
/// Opens the program behind a saved window, as a click on its symbol would. Only what stood on this desktop when the
/// workspace was saved, with the project or the tabs noted then, and never as administrator.
/// </summary>
internal static class Programs
{
    private const string Store = @"shell:AppsFolder\";

    public static bool CanOpen(SavedWindow window) => Find(window) is not null;

    /// <summary>Checked again: the file could have been changed.</summary>
    private static WindowContent? TabsOf(SavedWindow window) => Browser.HasTabs(window.AppId) && window.Content is { Tabs: { } tabs } content
        ? WindowContent.OfTabs(tabs.Select((t, i) => (t, i == content.ActiveTab))) : null;

    public static bool Open(SavedWindow window)
    {
        var tabs = TabsOf(window);
        if (Call(window) is not { } start) return false;
        // A running Chrome opens them itself, without coming to the front.
        if (tabs is not null && ChromeLink.Open(tabs)) return true;
        try
        {
            Process.Start(start)?.Dispose();
            if (tabs is { ActiveTab: > 0 }) _ = Task.Run(() => ChromeLink.ActivateLater(tabs));
            return true;
        }
        catch (Exception error) when (error is Win32Exception or IOException or InvalidOperationException) { return false; }
    }

    /// <summary>Asks a running browser for a page, as a click on a link would.</summary>
    public static bool OpenPage(DesktopWindow browser, string url)
    {
        if (!Browser.HasTabs(browser.AppId) || !PageAddress.IsWebsite(url) || !File.Exists(browser.AppPath)) return false;
        try
        {
            Process.Start(new ProcessStartInfo(browser.AppPath, [url]) { UseShellExecute = false })?.Dispose();
            return true;
        }
        catch (Exception error) when (error is Win32Exception or IOException or InvalidOperationException) { return false; }
    }

    /// <summary>How the program is called, or null if it is gone.</summary>
    internal static ProcessStartInfo? Call(SavedWindow window)
    {
        if (Find(window) is not { } place) return null;
        var start = place.StartsWith(Store, StringComparison.Ordinal)
            ? new ProcessStartInfo("explorer.exe") { ArgumentList = { place } }
            : new ProcessStartInfo(place) { WorkingDirectory = Path.GetDirectoryName(place)! };
        if (window.Content?.Project is { } project && Projects.IsEditor(window.AppId))
            foreach (var argument in Projects.Arguments(project) ?? []) start.ArgumentList.Add(argument);
        if (TabsOf(window) is { } tabs)
        {
            start.ArgumentList.Add("--new-window");
            var length = 0;
            // Windows takes about 32,000 characters.
            foreach (var tab in tabs.Tabs!.TakeWhile(t => (length += t.Length + 3) < 30000)) start.ArgumentList.Add(tab);
        }
        // Not through the shell: a program that wants administrator rights is refused then instead of asking for them.
        start.UseShellExecute = false;
        // Would turn VS Code and its relatives into a bare script runner.
        start.Environment.Remove("ELECTRON_RUN_AS_NODE");
        return start;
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

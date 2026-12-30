using System.Diagnostics;
using System.Net;
using System.Text;
using Microsoft.Win32;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

/// <summary>Which project and which tabs belong to a window.</summary>
public sealed class ContentTests
{
    private static void Know(TemporaryFolder data, string id, string kind, string uri, int daysAgo = 0)
    {
        var folder = Directory.CreateDirectory(Path.Combine(data.Path, "User", "workspaceStorage", id)).FullName;
        File.WriteAllText(Path.Combine(folder, "workspace.json"), $$"""{ "{{kind}}": "{{uri}}" }""");
        File.WriteAllText(Path.Combine(folder, "state.vscdb"), "");
        File.SetLastWriteTimeUtc(Path.Combine(folder, "state.vscdb"), DateTime.UtcNow.AddDays(-daysAgo));
    }

    [Fact]
    public void ProjectsAreFoundByTheirTitle()
    {
        using var data = new TemporaryFolder();
        var projects = new Projects(data.Path);
        Assert.Null(projects.Find("main.ts - PersonalOS - Visual Studio Code"));
        Know(data, "a", "folder", "file:///d%3A/Alt/PersonalOS", daysAgo: 9);
        Know(data, "b", "folder", "file:///d%3A/Projekte/PersonalOS");
        Know(data, "c", "workspace", "file:///d%3A/Projekte/Karo%20App.code-workspace");
        Know(data, "d", "folder", "file:///d%3A/main.ts");
        Assert.Equal("file:///d%3A/Projekte/PersonalOS", projects.Find("● main.ts - PersonalOS - Visual Studio Code"));
        Assert.Equal("file:///d%3A/Projekte/PersonalOS", projects.Find("PersonalOS - Visual Studio Code"));
        Assert.Equal("file:///d%3A/Projekte/Karo%20App.code-workspace", projects.Find("a - b.ts - Karo App (Arbeitsbereich) - Visual Studio Code"));
        Assert.Null(projects.Find("Willkommen - Visual Studio Code"));
        // Two of the same name: the open one, although the other was used later.
        Directory.CreateDirectory(Path.Combine(data.Path, "User", "globalStorage"));
        File.WriteAllText(Path.Combine(data.Path, "User", "globalStorage", "storage.json"), """{ "backupWorkspaces": { "folders": [ { "folderUri": "file:///d%3A/Alt/PersonalOS" } ] } }""");
        Assert.Equal("file:///d%3A/Alt/PersonalOS", projects.Find("PersonalOS - Visual Studio Code"));
    }

    [Fact]
    public void AProjectThatIsGoneIsNotAskedFor()
    {
        using var folder = new TemporaryFolder();
        var uri = UriOf(folder.Path);
        Assert.Equal(["--new-window", "--folder-uri", uri], Projects.Arguments(uri)!);
        Assert.Null(Projects.Arguments(uri + "/weg"));
        Assert.Null(Projects.Arguments(uri + "/weg.code-workspace"));
    }

    internal static string UriOf(string path) => "file:///" + path.Replace('\\', '/').Replace(":", "%3A").Replace(" ", "%20");

    [Fact]
    public void TabsBelongToTheWindowWithTheTitleInFront()
    {
        var desktop = FakeDesktop.WithTwoMonitors();
        WindowKey Window(string title) => desktop.Open("Google Chrome", title + " - Google Chrome", new(0, 0, 900, 900), appId: "chrome.exe|chrome");
        var (a, b, c) = (Window("Kurs – Audio wird wiedergegeben"), Window("Mail"), Window("Neuer Tab"));
        desktop.Open("Google Chrome", "Notizen", new(0, 0, 900, 900), appId: "chrome.exe|chrome._crx_abc");
        (string, string, bool)[] course = [("chrome://settings/", "Einstellungen", false), ("https://a.example/1", "Eins", false), ("https://a.example/2", "Kurs", true)];
        var found = Browser.Assign(desktop.Read().Windows, [[("https://m.example/", "Mail", true)], course, [("chrome://newtab/", "Neuer Tab", true)]]);
        Assert.Equal(["https://a.example/1", "https://a.example/2"], found[a].Tabs!);
        Assert.Equal(1, found[a].ActiveTab);
        Assert.Equal(["https://m.example/"], found[b].Tabs);
        Assert.Empty(found[c].Tabs!);
        // Two that look the same are not guessed.
        Window("Mail");
        Assert.Empty(Browser.Assign(desktop.Read().Windows, [[("https://m.example/", "Mail", true)], [("https://n.example/", "Mail", true)]]));
    }

    [Fact]
    public void OnlyWebsitesBecomeArguments()
    {
        var saved = new SavedWindow(Guid.NewGuid(), "chrome.exe|chrome", "Google Chrome", Environment.ProcessPath!, "", "", "", RelativeRect.Full, false, null,
            new(Tabs: ["--load-extension=C:\\x", "https://a.example/?q=\"1 2\"", "file:///C:/x", "javascript:alert(1)"]));
        Assert.Equal(["--new-window", "https://a.example/?q=\"1 2\""], Programs.Call(saved)!.ArgumentList);
        Assert.Empty(Programs.Call(saved with { AppId = "other.exe|" })!.ArgumentList);
    }
}

public sealed class ProgramFactAttribute : FactAttribute
{
    public ProgramFactAttribute(string variable)
    {
        if (Environment.GetEnvironmentVariable(variable) is not { Length: > 0 }) Skip = $"Needs {variable}";
    }
}

/// <summary>The real programs, with empty profiles of their own.</summary>
[Collection("Real windows")]
public sealed class RealContentTests : IDisposable
{
    private readonly TemporaryFolder folder = new();
    private readonly List<int> others = [.. Process.GetProcesses().Select(p => p.Id)];
    private readonly WindowsDesktop desktop;
    private readonly List<string> programs = [];

    public RealContentTests() => desktop = new(w => !others.Contains(w.Key.ProcessId) && programs.Contains(w.AppPath, StringComparer.OrdinalIgnoreCase));

    public void Dispose()
    {
        // Only what was started here.
        foreach (var process in Process.GetProcesses().Where(p => !others.Contains(p.Id)))
            try { if (programs.Contains(process.MainModule?.FileName ?? "", StringComparer.OrdinalIgnoreCase)) process.Kill(); }
            catch (Exception error) when (error is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        Thread.Sleep(500);
        folder.Dispose();
    }

    private T Until<T>(Func<T?> find, int seconds = 40) where T : class
    {
        var clock = Stopwatch.StartNew();
        while (clock.Elapsed.TotalSeconds < seconds)
        {
            if (find() is { } found) return found;
            Thread.Sleep(150);
        }
        throw new TimeoutException(string.Join(" / ", others is null ? [] : desktop.Read().Windows.Select(w => $"{w.AppId}: {w.Title}")));
    }

    [ProgramFact("CODE_EXE")]
    public void CodeOpensTheSameProject()
    {
        var exe = Environment.GetEnvironmentVariable("CODE_EXE")!;
        programs.Add(exe);
        var (data, uris) = (Path.Combine(folder.Path, "daten"), new List<string>());
        foreach (var name in new[] { "Mein Projekt", "Anderes" }) uris.Add(ContentTests.UriOf(Directory.CreateDirectory(Path.Combine(folder.Path, name)).FullName));
        foreach (var uri in uris)
        {
            var saved = new SavedWindow(Guid.NewGuid(), "code.exe|", "Visual Studio Code", exe, "", "", "", RelativeRect.Full, false, null, new(uri));
            var call = Programs.Call(saved)!;
            foreach (var extra in new[] { $"--user-data-dir={data}", $"--extensions-dir={Path.Combine(folder.Path, "ext")}", "--skip-welcome", "--disable-workspace-trust" }) call.ArgumentList.Insert(0, extra);
            Process.Start(call)!.Dispose();
            var known = new Projects(data);
            // Found again by what the window shows. The first one stays open beside the second.
            Until(() => desktop.Read().Windows.FirstOrDefault(w => Projects.IsEditor(w.AppId) && string.Equals(known.Find(w.Title), uri, StringComparison.OrdinalIgnoreCase)));
        }
        Assert.Equal(2, desktop.Read().Windows.Count);
    }

    [ProgramFact("CHROME_EXE")]
    public void ChromeOpensTheSameTabs()
    {
        var exe = Environment.GetEnvironmentVariable("CHROME_EXE")!;
        programs.Add(exe);
        var name = "Test" + Guid.NewGuid().ToString("N")[..8];
        Environment.SetEnvironmentVariable("PERSONAL_OS_CHROME", name);
        string[] registries = [@"Software\Chromium", @"Software\Google\Chrome for Testing"];
        using var server = new HttpListener();
        var address = $"http://localhost:{Random.Shared.Next(20000, 60000)}/";
        server.Prefixes.Add(address);
        server.Start();
        _ = Task.Run(async () =>
        {
            while (server.IsListening)
            {
                var call = await server.GetContextAsync();
                call.Response.ContentType = "text/html; charset=utf-8";
                call.Response.Close(Encoding.UTF8.GetBytes($"<title>Seite {call.Request.Url!.AbsolutePath[1..]}</title>"), false);
            }
        });
        try
        {
            foreach (var registry in registries) ChromeLink.Register(Environment.GetEnvironmentVariable("E2E_EXE") ?? Path.Combine(AppContext.BaseDirectory, "PersonalOS.exe"), folder.Path, registry);
            Assert.Null(ChromeLink.Read([]));
            var content = new WindowContent(Tabs: [address + "Eins", address + "Zwei?a=1&b=%22x%22", address + "Drei"], ActiveTab: 1);
            var saved = new SavedWindow(Guid.NewGuid(), "chrome.exe|x", "Chrome", exe, "", "", "", RelativeRect.Full, false, null, content);

            // Chrome is closed.
            var call = Programs.Call(saved)!;
            var extension = Path.GetFullPath(Environment.GetEnvironmentVariable("EXTENSION")!);
            foreach (var extra in new[] { $"--user-data-dir={Path.Combine(folder.Path, "profil")}", $"--load-extension={extension}", "--no-first-run", "--no-default-browser-check" }) call.ArgumentList.Insert(0, extra);
            Process.Start(call)!.Dispose();
            _ = ChromeLink.ActivateLater(content);
            Until(() => Shows(1, content));

            // Chrome is running.
            var second = new WindowContent(Tabs: [address + "Vier", address + "Fuenf"], ActiveTab: 1);
            Assert.True(ChromeLink.Open(second));
            Until(() => Shows(2, second));
            Until(() => Shows(2, content));
        }
        finally
        {
            Environment.SetEnvironmentVariable("PERSONAL_OS_CHROME", null);
            foreach (var registry in registries) Registry.CurrentUser.DeleteSubKeyTree(registry + @"\NativeMessagingHosts\com.personalos.companion", false);
            server.Stop();
        }

        WindowContent? Shows(int count, WindowContent wanted)
        {
            var windows = desktop.Read().Windows;
            return windows.Count == count && ChromeLink.Read(windows) is { } tabs && tabs.Count == count
                ? tabs.Values.FirstOrDefault(t => t.Tabs!.SequenceEqual(wanted.Tabs!) && t.ActiveTab == wanted.ActiveTab) : null;
        }
    }
}

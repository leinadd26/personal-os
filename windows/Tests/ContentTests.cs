using System.Diagnostics;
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

    private static BrowserWindow Reported(int id, PixelRect bounds, string title, WindowState? state = WindowState.Normal) =>
        new("Profil", id, bounds, state, [new(id * 10, "https://a.example/hinten", "Hinten", false), new(id * 10 + 1, $"https://a.example/{id}", title, true)]);

    [Fact]
    public void ABrowserWindowIsOnlyTakenIfItIsCertain()
    {
        var desktop = FakeDesktop.WithTwoMonitors();
        WindowKey Window(string title, PixelRect frame, WindowState state = WindowState.Normal) => desktop.Open("Google Chrome", title + " - Google Chrome", frame, state, appId: "chrome.exe|chrome");
        PixelRect left = new(-1500, 100, 900, 700), right = new(300, 100, 900, 700);
        IReadOnlyList<WindowKey?> Keys(params BrowserWindow[] windows) => [.. Browser.Assign(desktop.Read(), windows).Select(w => w.Key)];
        // The same size and the same number of tabs. The browser counts the invisible border.
        var (a, b) = (Window("Kurs – Audio wird wiedergegeben", left), Window("Mail", right));
        desktop.Open("Google Chrome", "Notizen", right, appId: "chrome.exe|chrome._crx_abc");
        var (first, second) = (Reported(1, new(-1508, 100, 916, 708), "Kurs"), Reported(2, new(292, 100, 916, 708), "Mail"));
        Assert.Equal([a, b], Keys(first, second));
        Assert.Equal([b, a], Keys(second, first));
        // The same title too: the place tells.
        desktop.Rename(a, "Mail - Google Chrome");
        Assert.Equal([a, b], Keys(Reported(1, left, "Mail"), Reported(2, right, "Mail")));
        // The title alone is not enough.
        Assert.Equal([null, b], Keys(Reported(1, new(-400, 500, 300, 300), "Mail"), second));
        // Nothing tells them apart, so nothing is guessed.
        desktop.Drag(a, right);
        Assert.Equal([null, null], Keys(Reported(1, right, "Mail"), Reported(2, right, "Mail")));
        desktop.Minimize(a);
        Assert.Equal([a, b], Keys(Reported(1, left, "Mail", WindowState.Minimized), Reported(2, right, "Mail")));
        Assert.Equal([null, b], Keys(Reported(1, left, "Anderes", WindowState.Minimized), Reported(2, right, "Mail")));
    }

    [Theory]
    [InlineData("https://a.example/kurs/3#absatz", "https://a.example/kurs/3/", true)]
    [InlineData("https://a.example/kurs?x=1&utm_source=b", "https://A.example/kurs?x=1", true)]
    [InlineData("https://a.example/kurs?x=1", "https://a.example/kurs?x=2", false)]
    [InlineData("https://a.example/#/kapitel/3", "https://a.example/#/kapitel/4", false)]
    [InlineData("chrome://settings/", "chrome://settings/", false)]
    public void AddressesMeanTheSamePage(string a, string b, bool isSame) => Assert.Equal(isSame, PageAddress.IsSame(a, b));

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
public sealed partial class RealContentTests : IDisposable
{
    private readonly TemporaryFolder folder = new();
    private readonly List<int> others = [.. Process.GetProcesses().Select(p => p.Id)];
    private readonly WindowsDesktop desktop;
    private readonly List<string> programs = [];
    /// <summary>More to say when something doesn't come.</summary>
    private Func<string>? Look { get; set; }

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
        throw new TimeoutException(string.Join(" / ", others is null ? [] : desktop.Read().Windows.Select(w => $"{w.AppId}: {w.Title}")) + Look?.Invoke());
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
}

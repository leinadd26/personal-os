using System.Diagnostics;
using System.Windows.Automation;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

/// <summary>Runs only where E2E_EXE names the finished program: it minimizes everything else on the desktop.</summary>
public sealed class EndToEndFactAttribute : FactAttribute
{
    public EndToEndFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("E2E_EXE") is not { Length: > 0 }) Skip = "Needs E2E_EXE and a desktop nobody is using";
    }
}

/// <summary>The finished EXE, used through its panel like by a person.</summary>
[Collection("Real windows")]
public sealed class EndToEndTests : IDisposable
{
    private readonly string exe = Environment.GetEnvironmentVariable("E2E_EXE") ?? "";
    private readonly TemporaryFolder folder = new();
    private readonly WindowsDesktop desktop = new();
    private Process? windows, app;

    public void Dispose()
    {
        app?.Kill();
        app?.WaitForExit();
        windows?.StandardInput.Close();
        folder.Dispose();
    }

    private Process Launch() => Process.Start(new ProcessStartInfo(exe) { ArgumentList = { "--data", folder.Path }, UseShellExecute = false })!;

    private DesktopWindow this[string title] => desktop.Read().Windows.Single(w => w.Title == title);

    private AutomationElement? Panel() => AutomationElement.RootElement.FindFirst(TreeScope.Children, new AndCondition(
        new PropertyCondition(AutomationElement.ProcessIdProperty, app!.Id), new PropertyCondition(AutomationElement.NameProperty, "Personal OS")));

    private AutomationElement Find(string name, ControlType? type = null)
    {
        var clock = Stopwatch.StartNew();
        while (clock.ElapsedMilliseconds < 15000)
        {
            try
            {
                Condition condition = new PropertyCondition(AutomationElement.NameProperty, name);
                if (type is not null) condition = new AndCondition(condition, new PropertyCondition(AutomationElement.ControlTypeProperty, type));
                if (Panel()?.FindFirst(TreeScope.Descendants, condition) is { } found) return found;
            }
            catch (ElementNotAvailableException) { }
            Thread.Sleep(50);
        }
        Shoot("e2e-nicht-gefunden");
        throw new InvalidOperationException($"„{name}“ is not in the panel");
    }

    private void Press(string name)
    {
        // Buttons take their name from the text in them.
        var button = Find(name);
        while (button.Current.ControlType != ControlType.Button) button = TreeWalker.ControlViewWalker.GetParent(button);
        var clock = Stopwatch.StartNew();
        while (!button.Current.IsEnabled && clock.ElapsedMilliseconds < 5000) Thread.Sleep(30);
        ((InvokePattern)button.GetCurrentPattern(InvokePattern.Pattern)).Invoke();
    }

    /// <summary>Opening the program again brings the panel back, whatever has the focus.</summary>
    private void Reopen()
    {
        using var second = Launch();
        Assert.True(second.WaitForExit(20000));
        Thread.Sleep(500);
    }

    private static void Shoot(string name)
    {
        if (Environment.GetEnvironmentVariable("SHOTS") is not { Length: > 0 } target) return;
        Directory.CreateDirectory(target);
        var area = Monitors.Primary(WindowsDesktop.ReadMonitors()).Bounds;
        using var image = new System.Drawing.Bitmap(area.Width, area.Height);
        using (var context = System.Drawing.Graphics.FromImage(image)) context.CopyFromScreen(0, 0, 0, 0, image.Size);
        image.Save(Path.Combine(target, name + ".png"));
    }

    [EndToEndFact]
    public void SaveStartRestartAndRestore()
    {
        var area = Monitors.Primary(WindowsDesktop.ReadMonitors()).WorkArea;
        PixelRect left = new RelativeRect(0, 0, 0.5, 1).In(area), right = new RelativeRect(0.5, 0, 0.5, 1).In(area), other = new RelativeRect(0.2, 0.15, 0.5, 0.5).In(area);
        var start = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "TestWindows.exe")) { RedirectStandardInput = true, RedirectStandardOutput = true, UseShellExecute = false };
        foreach (var title in new[] { "Editor", "Kurs", "Musik" }) start.ArgumentList.Add($"{title}|100|100|500|400|Normal|0");
        windows = Process.Start(start)!;
        Assert.Equal("ready", windows.StandardOutput.ReadLine());
        Thread.Sleep(500);
        foreach (var window in desktop.Read().Windows.Where(w => w.Title is not ("Editor" or "Kurs"))) desktop.Minimize(window.Key);
        desktop.Place(this["Editor"].Key, left, false);
        desktop.Place(this["Kurs"].Key, right, false);

        app = Launch();
        Press("Aktuelle Anordnung speichern");
        var name = Find("Name des Workspace", ControlType.Edit);
        ((ValuePattern)name.GetCurrentPattern(ValuePattern.Pattern)).SetValue("Programmieren");
        Thread.Sleep(600);
        Shoot("e2e-1-speichern");
        Press("Workspace speichern");
        Find("Workspace starten");

        // The desktop as it was before work: music in front, the rest minimized.
        desktop.Minimize(this["Editor"].Key, other, false);
        desktop.Minimize(this["Kurs"].Key);
        desktop.Place(this["Musik"].Key, other, false);
        Reopen();
        Shoot("e2e-2-vorher");
        Press("Workspace starten");
        Find("Workspace beenden");
        Find("2 Fenster angeordnet. 1 weiteres minimiert.");
        Thread.Sleep(700);
        Shoot("e2e-3-aktiv");
        Assert.InRange(this["Editor"].Frame.Distance(left), 0, 1);
        Assert.InRange(this["Kurs"].Frame.Distance(right), 0, 1);
        Assert.Equal(WindowState.Minimized, this["Musik"].State);

        // The companion ends without warning. The session and its way back are still there afterwards.
        app.Kill();
        app.WaitForExit();
        app = Launch();
        Find("Workspace aktiv");
        app.Kill();
        app.WaitForExit();

        // Meanwhile a window was moved. The companion says so, and leaves it there until asked.
        desktop.Place(this["Editor"].Key, other, false);
        app = Launch();
        Find("Anordnung geändert");
        Thread.Sleep(2000);
        Shoot("e2e-4-geaendert");
        Assert.InRange(this["Editor"].Frame.Distance(other), 0, 1);
        Press("Erneut anwenden");
        Find("Workspace aktiv");
        Assert.InRange(this["Editor"].Frame.Distance(left), 0, 1);
        Press("Workspace beenden");
        Find("Desktop wiederherstellen");
        Thread.Sleep(600);
        Shoot("e2e-5-beenden");
        Press("Desktop wiederherstellen");
        Find("Desktop wiederhergestellt.");
        Assert.InRange(this["Musik"].Frame.Distance(other), 0, 1);
        Assert.Equal(WindowState.Minimized, this["Editor"].State);
        Assert.InRange(this["Editor"].NormalFrame.Distance(other), 0, 1);
        Assert.Equal(WindowState.Minimized, this["Kurs"].State);
        Assert.False(File.Exists(Path.Combine(folder.Path, "session.json")));
        Assert.False(File.Exists(Path.Combine(folder.Path, "fehler.log")));
        Shoot("e2e-6-wiederhergestellt");
    }

    /// <summary>A build is put into the folder while the old one runs. Nothing else on the desktop is touched.</summary>
    [EndToEndFact]
    public void ANewVersionTakesOver()
    {
        var place = Path.Combine(folder.Path, "Programm", "PersonalOS.exe");
        Directory.CreateDirectory(Path.GetDirectoryName(place)!);
        File.Copy(exe, place);
        app = Process.Start(new ProcessStartInfo(place) { ArgumentList = { "--data", Path.Combine(folder.Path, "Daten"), "--autostart" }, UseShellExecute = false })!;
        var old = app;
        Thread.Sleep(5000);
        Assert.False(old.HasExited);

        File.Move(place, Path.ChangeExtension(place, ".alt.exe"));
        File.Copy(exe, place);
        File.SetLastWriteTimeUtc(place, DateTime.UtcNow);
        Assert.True(old.WaitForExit(30000), "The old version is still running");
        Thread.Sleep(4000);
        app = Assert.Single(Process.GetProcessesByName("PersonalOS"), p => p.MainModule?.FileName == place);
        Assert.False(File.Exists(Path.Combine(folder.Path, "Daten", "fehler.log")));
    }

    /// <summary>With the real entry in Windows, so only on a PC of its own.</summary>
    [EndToEndFact]
    public void StartsWithWindowsWithoutShowingItself()
    {
        if (Environment.GetEnvironmentVariable("CI") is null) return;
        const string key = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run";
        app = Process.Start(exe);
        Find("Aktuelle Anordnung speichern");
        var command = Assert.IsType<string>(Microsoft.Win32.Registry.GetValue(key, "Personal OS", null));
        Assert.Equal($"\"{exe}\" --autostart", command);
        app.Kill();
        app.WaitForExit();

        // As Windows does it at sign-in.
        app = Process.Start(exe, "--autostart");
        Thread.Sleep(5000);
        Assert.False(app.HasExited);
        Assert.True(Panel() is null || Panel()!.Current.IsOffscreen, "The panel is open");
        using (var second = Process.Start(exe)) Assert.True(second.WaitForExit(20000));
        Find("Aktuelle Anordnung speichern");
    }

    /// <summary>Only looks: nothing on the desktop changes.</summary>
    [EndToEndFact]
    public void OpensQuicklyAndOnlyOnce()
    {
        var clock = Stopwatch.StartNew();
        app = Launch();
        Find("Aktuelle Anordnung speichern");
        Assert.InRange(clock.ElapsedMilliseconds, 0, 15000);
        Reopen();
        Assert.False(app.HasExited);
        Assert.DoesNotContain(desktop.Read().Windows, w => w.Key.ProcessId == app.Id);
    }
}

using System.Diagnostics;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

/// <summary>
/// Real windows on the monitors of this PC. Only windows of the tests are ever touched, so this may run while
/// somebody works. With a monitor on the left, that one is used, with its negative coordinates.
/// </summary>
[Collection("Real windows")]
public sealed class RealWindowsTests : IDisposable
{
    private readonly string mark = "Personal OS Test " + Guid.NewGuid().ToString("N")[..6];
    private readonly List<Process> programs = [];
    private readonly WindowsDesktop desktop;
    private readonly MonitorInfo main, side;

    public RealWindowsTests()
    {
        desktop = new(w => w.Title.StartsWith(mark));
        var monitors = WindowsDesktop.ReadMonitors();
        main = Monitors.Primary(monitors);
        side = monitors.FirstOrDefault(m => m.Bounds.X < 0) ?? monitors.FirstOrDefault(m => !m.IsPrimary) ?? main;
    }

    public void Dispose()
    {
        foreach (var program in programs)
        {
            program.StandardInput.Close();
            if (!program.WaitForExit(3000)) program.Kill();
            program.Dispose();
        }
    }

    private Process Open(params (string Name, PixelRect Frame, string State, int MinWidth)[] windows)
    {
        var start = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "TestWindows.exe")) { RedirectStandardInput = true, RedirectStandardOutput = true, UseShellExecute = false };
        foreach (var (name, frame, state, min) in windows) start.ArgumentList.Add($"{mark} {name}|{frame.X}|{frame.Y}|{frame.Width}|{frame.Height}|{state}|{min}");
        var program = Process.Start(start)!;
        programs.Add(program);
        Assert.Equal("ready", program.StandardOutput.ReadLine());
        Thread.Sleep(250);
        return program;
    }

    private Process Open(string name, PixelRect frame, string state = "Normal", int min = 0) => Open((name, frame, state, min));

    private DesktopWindow this[string name] => desktop.Read().Windows.Single(w => w.Title == $"{mark} {name}");

    private static PixelRect Part(MonitorInfo monitor, double x, double y, double width, double height) => new RelativeRect(x, y, width, height).In(monitor.WorkArea);

    [Fact]
    public void MonitorsHaveLastingIdsAndOneIsTheMainOne()
    {
        var monitors = WindowsDesktop.ReadMonitors();
        Assert.Single(monitors, m => m.IsPrimary);
        Assert.Equal(monitors.Count, monitors.Select(m => m.Id).Distinct().Count());
        Assert.Equal(new(0, 0), (main.Bounds.X, main.Bounds.Y));
        Assert.All(monitors, m => Assert.True(m.Scale >= 1));
    }

    [Fact]
    public void PlacingIsExactOnEveryMonitor()
    {
        Open("A", Part(main, 0.2, 0.2, 0.4, 0.4));
        foreach (var monitor in WindowsDesktop.ReadMonitors())
            foreach (var frame in new[] { Part(monitor, 0, 0, 0.5, 1), Part(monitor, 0.5, 0, 0.5, 1), Part(monitor, 0.13, 0.21, 0.6, 0.5) })
            {
                Assert.Equal(MoveResult.Done, desktop.Place(this["A"].Key, frame, false));
                Assert.InRange(this["A"].Frame.Distance(frame), 0, 1);
            }
    }

    [Fact]
    public void AWindowIsMaximizedOnTheMonitorItBelongsTo()
    {
        Open("A", Part(main, 0.2, 0.2, 0.4, 0.4), "Maximized");
        foreach (var monitor in new[] { side, main, side })
        {
            var normal = Part(monitor, 0.1, 0.1, 0.5, 0.5);
            Assert.Equal(MoveResult.Done, desktop.Place(this["A"].Key, normal, true));
            var now = this["A"];
            Assert.Equal(WindowState.Maximized, now.State);
            Assert.Equal(monitor.Id, Monitors.Containing(now.Frame, WindowsDesktop.ReadMonitors()).Id);
            Assert.Equal(normal, now.NormalFrame);
        }
    }

    [Fact]
    public void AMinimizedWindowKeepsWhereItReturnsTo()
    {
        Open("A", Part(side, 0.2, 0.2, 0.4, 0.4));
        var normal = Part(side, 0.3, 0.1, 0.5, 0.5);
        Assert.Equal(MoveResult.Done, desktop.Minimize(this["A"].Key, normal, true));
        Assert.Equal((WindowState.Minimized, normal, true), (this["A"].State, this["A"].NormalFrame, this["A"].ReturnsMaximized));
    }

    [Fact]
    public void AWindowTooLargeForItsPlaceStaysInside()
    {
        var least = main.WorkArea.Width / 2;
        Open("A", Part(main, 0, 0, 0.6, 0.5), min: least);
        var place = Part(side, 0.9, 0.2, 0.1, 0.4);
        Assert.Equal(MoveResult.Elsewhere, desktop.Place(this["A"].Key, place, false));
        var frame = this["A"].Frame;
        Assert.Equal(frame, frame.Inside(side.WorkArea));
    }

    [Fact]
    public void AProgramThatHangsDoesntHoldAnythingUp()
    {
        var program = Open("A", Part(main, 0.2, 0.2, 0.4, 0.4));
        var key = this["A"].Key;
        program.StandardInput.WriteLine("hang 9000");
        Thread.Sleep(300);
        var clock = Stopwatch.StartNew();
        var result = desktop.Place(key, Part(side, 0, 0, 0.5, 0.5), false);
        desktop.Stack([key]);
        Assert.NotEqual(MoveResult.Done, result);
        Assert.InRange(clock.ElapsedMilliseconds, 0, 5000);
        program.Kill();
    }

    [Fact]
    public void AClosedWindowIsGone()
    {
        var program = Open("A", Part(main, 0.2, 0.2, 0.4, 0.4));
        var key = this["A"].Key;
        program.StandardInput.WriteLine("close 0");
        Thread.Sleep(300);
        Assert.Equal(MoveResult.Gone, desktop.Place(key, main.WorkArea, false));
        Assert.Equal(MoveResult.Gone, desktop.Minimize(key));
    }

    [Fact]
    public async Task TwoWorkspacesAndBackWithRealWindows()
    {
        using var folder = new TemporaryFolder();
        // Two windows of one program, and two others.
        Open(("Editor links", Part(side, 0, 0, 0.5, 1), "Normal", 0), ("Editor rechts", Part(side, 0.5, 0, 0.5, 1), "Normal", 0));
        // Without their invisible borders, as Windows' own snapping does it.
        desktop.Place(this["Editor links"].Key, Part(side, 0, 0, 0.5, 1), false);
        desktop.Place(this["Editor rechts"].Key, Part(side, 0.5, 0, 0.5, 1), false);
        Open("Kurs", Part(main, 0.1, 0.1, 0.5, 0.5), "Maximized");
        Open("Chat", Part(side, 0.2, 0.2, 0.5, 0.6), "Minimized");
        var service = new CompanionService(desktop, folder.Store);
        var work = service.Save("Programmieren", desktop.Read().Monitors, Arrangement.Capture(desktop.Read()))!;
        Assert.Equal(3, work.Windows.Count);

        // Another arrangement: only the chat, in front.
        foreach (var name in new[] { "Editor links", "Editor rechts", "Kurs" }) desktop.Minimize(this[name].Key);
        desktop.Place(this["Chat"].Key, Part(main, 0.25, 0, 0.5, 1), false);
        var talk = service.Save("Besprechung", desktop.Read().Monitors, Arrangement.Capture(desktop.Read()))!;

        // The desktop from before.
        desktop.Place(this["Chat"].Key, Part(side, 0.1, 0.1, 0.6, 0.7), false);
        desktop.Place(this["Editor links"].Key, Part(main, 0.3, 0.3, 0.4, 0.4), false);
        desktop.Stack([this["Editor links"].Key, this["Chat"].Key]);
        var before = desktop.Read();

        var clock = Stopwatch.StartNew();
        var outcome = await service.Execute(new StartCommand(work.Id, 1, null));
        Assert.True(outcome.Kind == OutcomeKind.Done, string.Join(", ", outcome.Problems ?? []));
        Assert.InRange(clock.ElapsedMilliseconds, 0, 4000);
        Assert.InRange(this["Editor links"].Frame.Distance(Part(side, 0, 0, 0.5, 1)), 0, 1);
        Assert.InRange(this["Editor rechts"].Frame.Distance(Part(side, 0.5, 0, 0.5, 1)), 0, 1);
        Assert.Equal((WindowState.Maximized, main.Id), (this["Kurs"].State, Monitors.Containing(this["Kurs"].Frame, desktop.Read().Monitors).Id));
        Assert.Equal(WindowState.Minimized, this["Chat"].State);

        Assert.Equal(OutcomeKind.Done, (await service.Execute(new StartCommand(talk.Id, 1, service.Session!.Id))).Kind);
        Assert.InRange(this["Chat"].Frame.Distance(Part(main, 0.25, 0, 0.5, 1)), 0, 1);
        Assert.Equal(WindowState.Minimized, this["Kurs"].State);

        Open("Notiz", Part(main, 0.4, 0.4, 0.3, 0.3));
        Assert.Equal(OutcomeKind.Done, (await service.Execute(new EndCommand(service.Session!.Id, true))).Kind);
        foreach (var window in before.Windows)
        {
            var now = desktop.Read().Find(window.Key)!;
            Assert.Equal((window.Title, window.State), (now.Title, now.State));
            Assert.True(now.NormalFrame.Distance(window.NormalFrame) <= 1, $"{window} is now {now}");
        }
        Assert.Equal(WindowState.Minimized, this["Notiz"].State);
        // And who was in front is in front again.
        var visible = desktop.Read().Windows.Where(w => w.State != WindowState.Minimized).Select(w => w.Title).ToList();
        Assert.Equal([$"{mark} Editor links", $"{mark} Chat"], visible);
    }
}

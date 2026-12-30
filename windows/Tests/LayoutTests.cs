namespace PersonalOS.Companion.Tests;

public class LayoutTests
{
    private static readonly MonitorInfo Main = FakeDesktop.Main, Left = FakeDesktop.Left;

    private static MonitorInfo Monitor(string id, int x, int y, int width, int height, bool isPrimary = false, double scale = 1) =>
        new($@"\\?\DISPLAY#{id}#x", new(x, y, width, height), new(x, y, width, height - (isPrimary ? 48 : 0)), isPrimary, scale);

    [Theory]
    [InlineData(-1920, 0, 960, 1200)]
    [InlineData(-960, 0, 960, 1200)]
    [InlineData(-1801, 37, 777, 555)]
    [InlineData(-1920, 0, 1920, 1200)]
    public void PlacesOnTheLeftMonitorComeBackExactly(int x, int y, int width, int height)
    {
        var frame = new PixelRect(x, y, width, height);
        var relative = RelativeRect.Of(frame, Left.WorkArea);
        Assert.InRange(relative.X, 0, 1);
        Assert.Equal(frame, relative.In(Left.WorkArea));
    }

    [Fact]
    public void HalvesStillTouchAfterAChangeOfSize()
    {
        var left = RelativeRect.Of(new(-1920, 0, 960, 1200), Left.WorkArea);
        var right = RelativeRect.Of(new(-960, 0, 960, 1200), Left.WorkArea);
        var other = new PixelRect(-2561, 13, 2561, 1399);
        Assert.Equal(left.In(other).Right, right.In(other).X);
        Assert.Equal(other.Right, right.In(other).Right);
    }

    [Fact]
    public void AnotherScaleKeepsTheShareOfTheScreen()
    {
        var sharp = Monitor("SHARP", -3840, -200, 3840, 2160, scale: 2);
        Assert.Equal(new PixelRect(-3840 + 1920, -200, 1920, 2160), RelativeRect.Of(new(-960, 0, 960, 1200), Left.WorkArea).In(sharp.WorkArea));
    }

    [Fact]
    public void NothingEndsUpOutside()
    {
        var relative = RelativeRect.Of(new(-2100, -50, 900, 1300), Left.WorkArea);
        var frame = relative.In(new(-1280, 0, 1280, 720));
        Assert.Equal(frame, frame.Inside(new(-1280, 0, 1280, 720)));
        Assert.Equal(new(-1920, 0, 900, 1200), relative.In(Left.WorkArea));
    }

    [Fact]
    public void AWindowBelongsToTheMonitorThatShowsMostOfIt()
    {
        MonitorInfo[] both = [Left, Main];
        Assert.Equal(Left, Monitors.Containing(new(-600, 100, 1000, 500), both));
        Assert.Equal(Main, Monitors.Containing(new(-400, 100, 1000, 500), both));
        // Off the desk, the nearest one counts.
        Assert.Equal(Left, Monitors.Containing(new(-5000, 100, 100, 100), both));
    }

    [Fact]
    public void NamesFollowThePlaceOnTheDeskNotTheNumber()
    {
        Assert.Equal(["Linker Monitor", "Hauptmonitor"], Monitors.InOrder([Main, Left]).Select(m => Monitors.Name(m, [Main, Left])));
        var right = Monitor("C", 1920, 0, 1920, 1080);
        var above = Monitor("D", 200, -1080, 1920, 1080);
        MonitorInfo[] four = [Main, right, above, Left];
        Assert.Equal(["Linker Monitor", "Hauptmonitor", "Oberer Monitor", "Rechter Monitor"], Monitors.InOrder(four).Select(m => Monitors.Name(m, four)));
        var far = Monitor("E", -3840, 0, 1920, 1080);
        Assert.Equal("Linker Monitor 1", Monitors.Name(far, [far, Left, Main]));
    }

    [Fact]
    public void MonitorsAreFoundByDeviceEvenIfTheirPlacesWereSwapped()
    {
        var swappedMain = Main with { Bounds = new(1920, 0, 1920, 1200), IsPrimary = false };
        var swappedLeft = Left with { Bounds = new(0, 0, 1920, 1200), IsPrimary = true };
        var match = Monitors.Match([Left, Main], [swappedLeft, swappedMain]);
        Assert.Equal(swappedMain, match[Main.Id]);
        Assert.Equal(swappedLeft, match[Left.Id]);
    }

    [Fact]
    public void ANewMonitorOnTheSameSideTakesOver()
    {
        var other = Monitor("NEW", -2560, 0, 2560, 1440);
        var match = Monitors.Match([Left, Main], [other, Main]);
        Assert.Equal(other, match[Left.Id]);
        // One on the other side doesn't: it is somewhere else on the desk.
        Assert.False(Monitors.Match([Left, Main], [Main, Monitor("NEW", 1920, 0, 2560, 1440)]).ContainsKey(Left.Id));
    }

    [Fact]
    public void AnUnpluggedMonitorIsMissing() => Assert.False(Monitors.Match([Left, Main], [Main]).ContainsKey(Left.Id));

    [Fact]
    public void AMaximizedWindowIsSavedOnTheMonitorItCovers()
    {
        var desktop = FakeDesktop.WithTwoMonitors();
        var key = desktop.Open("Chrome", "Kurs", new(100, 100, 800, 600));
        var snapshot = desktop.Read();
        // Maximized on the left although its normal position is on the main monitor.
        var moved = snapshot with { Windows = [desktop[key] with { State = WindowState.Maximized, Frame = Left.WorkArea }] };
        var saved = Assert.Single(Arrangement.Capture(moved));
        Assert.Equal(Left.Id, saved.MonitorId);
        Assert.True(saved.IsMaximized);
        Assert.Equal(RelativeRect.Full, saved.Covers);
        Assert.Equal(Left, Monitors.Containing(saved.Frame.In(Left.WorkArea), [Left, Main]));
    }

    [Theory]
    [InlineData("Lektion 4 - Google Chrome", "Google Chrome", "Lektion 4")]
    [InlineData("App.cs - PersonalOS - Visual Studio Code", "Visual Studio Code", "App.cs - PersonalOS")]
    [InlineData("Discord", "Discord", "")]
    [InlineData("Notizen – Editor", "Editor", "Notizen")]
    [InlineData("A - B", "Spotify", "A - B")]
    public void TitlesDontRepeatTheProgram(string title, string app, string label) => Assert.Equal(label, WindowTitle.WithoutApp(title, app));

    [Fact]
    public void ThePreviewContainsNeitherTitlesNorPaths()
    {
        var desktop = FakeDesktop.WithTwoMonitors();
        desktop.Open("Chrome", "Geheimer Titel", new(-1920, 0, 960, 1200));
        var text = System.Text.Json.JsonSerializer.Serialize(LayoutPreview.Of(desktop.Monitors, Arrangement.Capture(desktop.Read())));
        Assert.Contains("Linker Monitor", text);
        Assert.DoesNotContain("Geheim", text);
        Assert.DoesNotContain("Apps", text);
    }
}

using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using PersonalOS.Companion.Core.Cloud;
using PersonalOS.Companion.Panel;
using Page = PersonalOS.Companion.Panel.Page;

namespace PersonalOS.Companion.Tests;

/// <summary>
/// The panel with an invented desk. Every state is checked and, if SHOTS names a folder, saved as a picture.
/// </summary>
public sealed partial class PanelTests
{
    private static readonly string Programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), Local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);

    /// <summary>Real symbols where the programs are installed, so that the pictures look as in use.</summary>
    private static string PathOf(string app) => new[]
    {
        Path.Combine(Programs, "Google", "Chrome", "Application", "chrome.exe"), Path.Combine(Local, "Programs", "Microsoft VS Code", "Code.exe"),
        Path.Combine(Local, "Discord", "Update.exe"), Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Spotify", "Spotify.exe"),
    }.FirstOrDefault(p => File.Exists(p) && app.EndsWith(p.Contains("chrome") ? "Chrome" : p.Contains("Code") ? "Code" : p.Contains("Discord") ? "Discord" : "Spotify"))
        ?? Path.Combine(Environment.SystemDirectory, "notepad.exe");

    private sealed class Stage : IDisposable
    {
        private readonly TemporaryFolder folder = new();
        public FakeDesktop Desktop { get; }
        public PanelModel Model { get; private set; }
        public PanelWindow Window { get; private set; }
        public WindowKey Chrome { get; }
        public WindowKey Code { get; }
        public FakeCloud Cloud { get; } = new();
        public Connection Connection { get; private set; }

        public Stage(IReadOnlyList<MonitorInfo>? monitors = null, bool isEmpty = false)
        {
            Desktop = new(monitors ?? [FakeDesktop.Left, FakeDesktop.Main]);
            Open("Spotify", "Spotify", new(200, 100, 1200, 800), WindowState.Minimized);
            Open("Discord", "Discord", new(-1500, 200, 1000, 700), WindowState.Minimized);
            Code = Open("Visual Studio Code", "PersonalOS - Visual Studio Code", new(-1920, 0, 1920, 1200));
            Chrome = Open("Google Chrome", "Onlinekurs · Lektion 4 - Google Chrome", new(0, 0, 1920, 1152));
            var service = new CompanionService(Desktop, folder.Store);
            if (!isEmpty) service.Save("Programmieren", Desktop.Monitors, Arrangement.Capture(Desktop.Read()));
            Connection = new(service, Cloud, folder.Store, "Schreibtisch");
            Model = new(service, Connection);
            Window = new(Model);
        }

        public WindowKey Open(string app, string title, PixelRect frame, WindowState state = WindowState.Normal) => Desktop.Open(app, title, frame, state, PathOf(app));

        /// <summary>Ends and starts again, as for an update.</summary>
        public void Restart()
        {
            Window.Close();
            var service = new CompanionService(Desktop, folder.Store);
            Connection = new(service, Cloud, folder.Store, "Schreibtisch");
            Model = new(service, Connection);
            Window = new(Model);
        }

        /// <summary>Discord on the left, Spotify in front, the work minimized.</summary>
        public void Relax()
        {
            foreach (var window in Desktop.Read().Windows)
                if (window.AppName is "Spotify" or "Discord") Desktop.Drag(window.Key, window.NormalFrame);
                else Desktop.Minimize(window.Key);
        }

        public T Page<T>() where T : Page => Assert.IsType<T>(Model.Page);

        public void Shoot(string name)
        {
            var root = (FrameworkElement)Window.Content;
            for (var round = 0; round < 3; round++)
            {
                root.Measure(new(392 + 48, 900));
                root.Arrange(new(0, 0, 392 + 48, 900));
                root.UpdateLayout();
                Wait(140);
            }
            // The card is as high as its content and nothing in it is cut off.
            Assert.InRange(root.ActualHeight, 100, 852);
            Snap(name);
        }

        /// <summary>The panel as it looks at this moment.</summary>
        public void Snap(string name)
        {
            var root = (FrameworkElement)Window.Content;
            if (Environment.GetEnvironmentVariable("SHOTS") is not { Length: > 0 } target) return;
            Directory.CreateDirectory(target);
            const double scale = 1.5;
            int width = 440, height = (int)root.ActualHeight + 48;
            var ground = new DrawingVisual();
            var offset = VisualTreeHelper.GetOffset(root);
            using (var context = ground.RenderOpen())
            {
                context.DrawRectangle(new LinearGradientBrush(Color.FromRgb(0x28, 0x49, 0x79), Color.FromRgb(0x4A, 0x44, 0xB0), 60), null, new(0, 0, width, height));
                context.DrawRectangle(new VisualBrush(root) { Stretch = Stretch.None, ViewboxUnits = BrushMappingMode.Absolute, Viewbox = new(offset.X - 24, offset.Y - 24, width, height) }, null, new(0, 0, width, height));
            }
            var image = new RenderTargetBitmap((int)(width * scale), (int)(height * scale), 96 * scale, 96 * scale, PixelFormats.Pbgra32);
            image.Render(ground);
            var encoder = new PngBitmapEncoder { Frames = { BitmapFrame.Create(image) } };
            using var file = File.Create(Path.Combine(target, name + ".png"));
            encoder.Save(file);
        }

        /// <summary>Everything a screen reader can press has a name.</summary>
        public void AssertNamed()
        {
            foreach (var control in Descendants((DependencyObject)Window.Content).OfType<Control>().Where(c => c is Button or CheckBox or TextBox && c.IsVisible))
            {
                var peer = System.Windows.Automation.Peers.UIElementAutomationPeer.CreatePeerForElement(control);
                Assert.False(string.IsNullOrWhiteSpace(peer.GetName()) && !Descendants(control).OfType<TextBlock>().Any(t => t.Text != ""), $"{control} has no name");
            }
        }

        public void Dispose()
        {
            Window.Close();
            Task.Run(async () => await Connection.DisposeAsync()).Wait();
            folder.Dispose();
        }
    }

    private static IEnumerable<DependencyObject> Descendants(DependencyObject parent)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            yield return child;
            foreach (var below in Descendants(child)) yield return below;
        }
    }

    private static void Wait(int milliseconds)
    {
        var frame = new DispatcherFrame();
        var timer = new DispatcherTimer(TimeSpan.FromMilliseconds(milliseconds), DispatcherPriority.Background, (_, _) => frame.Continue = false, Dispatcher.CurrentDispatcher);
        Dispatcher.PushFrame(frame);
        timer.Stop();
    }

    private static void Until(Func<bool> isTrue)
    {
        for (var i = 0; i < 200 && !isTrue(); i++) Wait(15);
        Assert.True(isTrue());
    }

    /// <summary>WPF wants a thread of its own, and one application for the whole process.</summary>
    private static readonly Lazy<Dispatcher> Ui = new(() =>
    {
        var ready = new TaskCompletionSource<Dispatcher>();
        var thread = new Thread(() =>
        {
            Motion.Override = true;
            _ = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            // Clocks only run once something is on its way to a screen. This one is never visible.
            _ = new System.Windows.Interop.HwndSource(new("Uhr") { WindowStyle = unchecked((int)0x80000000), Width = 1, Height = 1 }) { RootVisual = new Border() };
            SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext());
            ready.SetResult(Dispatcher.CurrentDispatcher);
            Dispatcher.Run();
        }) { IsBackground = true };
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        return ready.Task.Result;
    });

    private static void Show(Action<Stage> test, IReadOnlyList<MonitorInfo>? monitors = null, bool isEmpty = false) => Ui.Value.Invoke(() =>
    {
        using var stage = new Stage(monitors, isEmpty);
        test(stage);
    });

    [Fact]
    public void FromTheFirstOpeningToASavedWorkspace() => Show(stage =>
    {
        stage.Shoot("01-leer");
        Assert.True(stage.Page<HomePage>().IsEmpty);
        stage.Page<HomePage>().Save.Execute(null);
        var save = stage.Page<SavePage>();
        Assert.False(save.Save.CanExecute(null));
        stage.Shoot("02-speichern");
        stage.AssertNamed();
        Assert.Equal(["Visual Studio Code", "Google Chrome"], save.Rows.Select(r => r.AppName));

        foreach (var row in save.Rows) row.IsIncluded = false;
        save.Name = "Programmieren";
        Assert.False(save.Save.CanExecute(null));
        Assert.Equal("Mindestens ein Fenster auswählen", save.SaveText);
        save.Rows[1].IsIncluded = true;
        Assert.All(save.Picture.Layout.Monitors, m => Assert.Equal(m.IsPrimary ? 1 : 0, m.Windows.Count));
        stage.Shoot("03-speichern-ausgeschlossen");
        save.Rows[0].IsIncluded = true;
        save.Save.Execute(null);
        Assert.Equal("Programmieren", stage.Page<HomePage>().Name);
        // Saved is not started.
        Assert.False(stage.Page<HomePage>().IsActive);
        stage.Shoot("04-gespeichert");
    }, isEmpty: true);

    [Fact]
    public void ATakenNameIsOnlyReplacedOnPurpose() => Show(stage =>
    {
        stage.Page<HomePage>().Save.Execute(null);
        var save = stage.Page<SavePage>();
        save.Name = "programmieren";
        Assert.False(save.Save.CanExecute(null));
        Assert.Equal("„Programmieren“ ersetzen", save.ReplaceText);
        stage.Shoot("05-name-vergeben");
        save.Replace.Execute(null);
        Assert.Equal(2, Assert.Single(stage.Model.Service.Workspaces).Revision);
    });

    [Fact]
    public void StartAndEnd() => Show(stage =>
    {
        stage.Relax();
        stage.Model.Refresh();
        stage.Shoot("06-bereit");
        stage.Page<HomePage>().Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        var home = stage.Page<HomePage>();
        Assert.True(home.IsActive);
        Assert.Equal("2 Fenster angeordnet. 2 weitere minimiert.", home.Notice!.Text);
        stage.Shoot("07-aktiv");
        stage.AssertNamed();

        stage.Open("Editor", "Neue Notiz", new(500, 300, 700, 500));
        home.End.Execute(null);
        var end = stage.Page<EndPage>();
        Assert.Equal("Discord und Spotify kommen zurück. Google Chrome und Visual Studio Code werden wieder minimiert. Neu Geöffnetes (Editor) bleibt offen und wird minimiert.", end.Text);
        stage.Shoot("08-beenden");
        end.Restore.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Model.Page is HomePage);
        Assert.False(stage.Page<HomePage>().IsActive);
        stage.Shoot("09-wiederhergestellt");
    });

    /// <summary>In motion: windows fly to their places, others sink away, and in the end everything stands still where it belongs.</summary>
    [Fact]
    public void TheStartInMotion() => Show(stage =>
    {
        stage.Relax();
        stage.Shoot("film-00");
        Motion.Override = false;
        try
        {
            stage.Page<HomePage>().Start.Execute(null);
            for (var frame = 1; frame <= 22; frame++)
            {
                Wait(25);
                // Never the text of something else in between.
                Assert.Equal(stage.Model.IsBusy || !stage.Page<HomePage>().HasNotice ? "Wird angeordnet …" : "Hierher wechseln", stage.Page<HomePage>().StartText);
                stage.Snap($"film-{frame:00}");
            }
            Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
            Wait(900);
            var view = Descendants((DependencyObject)stage.Window.Content).OfType<PreviewView>().Single();
            var panes = view.Children.OfType<Border>().ToList();
            Assert.Equal(2, panes.Count);
            Assert.All(panes, p => Assert.Equal(1, p.Opacity));
            var places = PreviewView.Arrange(view.Picture!.Layout, view.ActualWidth).Screens;
            Assert.All(panes, p => Assert.Contains(places.Values, s => Math.Abs(s.X + 4 - Canvas.GetLeft(p)) < 0.6 && Math.Abs(s.Width - 8 - p.Width) < 0.6));
        }
        finally { Motion.Override = true; }
    });

    [Fact]
    public void UnclearAndMissingWindowsAndAMissingMonitor() => Show(stage =>
    {
        stage.Desktop.Close(stage.Chrome);
        stage.Desktop.Close(stage.Code);
        stage.Open("Google Chrome", "Posteingang - Google Chrome", new(0, 0, 900, 900));
        stage.Open("Google Chrome", "Onlinekurs · Lektion 5 - Google Chrome", new(0, 0, 900, 900), WindowState.Minimized);
        stage.Page<HomePage>().Start.Execute(null);
        var page = stage.Page<StartPage>();
        Assert.Equal(2, page.Questions.Count);
        Assert.Equal("Ohne fehlende Fenster starten", page.StartText);
        Assert.Equal("Onlinekurs · Lektion 5", page.Questions[0].Options.Single(o => o.IsSelected).Title);
        stage.Shoot("10-zuordnen");
        stage.AssertNamed();

        page.Questions[1].ShowOthers.Execute(null);
        // The same window for both: the first one gives it up.
        page.Questions[1].Others.Single(o => o.Title == "Onlinekurs · Lektion 5").IsSelected = true;
        Assert.DoesNotContain(page.Questions[0].Options, o => o.IsSelected);
        page.Questions[0].Options.Single(o => o.Title == "Posteingang").IsSelected = true;
        Assert.Equal("Workspace starten", page.StartText);

        stage.Desktop.Monitors = [FakeDesktop.Main];
        page.CheckAgain();
        Assert.Equal("Linker Monitor ist nicht angeschlossen. 1 Fenster kommt beim Start auf den Hauptmonitor.", page.MonitorText);
        stage.Shoot("11-monitor-fehlt");
        page.Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Model.Page is HomePage { HasNotice: true });
        Assert.True(stage.Page<HomePage>().IsActive);
        stage.Shoot("12-ersatzmonitor");
    });

    [Fact]
    public void SavingSaysWhetherTheTabsAreThere()
    {
        var browser = new SavedWindow(Guid.NewGuid(), "chrome.exe|chrome", "Google Chrome", "", "", "", "", RelativeRect.Full, false, null);
        Workspace With(params SavedWindow[] windows) => new(Guid.NewGuid(), 1, "A", default, [], windows);
        var full = browser with { Content = new(Tabs: ["https://a.example/", "https://b.example/"]) };
        Assert.Equal(("Gespeichert mit 1 Fenster und 2 Tabs.", null), (Notice.AfterSave(With(full)).Text, Notice.AfterSave(With(full)).Details));
        Assert.Equal(["Tabs aus Chrome sind nicht dabei. Dafür braucht Chrome die Erweiterung von Personal OS."], Notice.AfterSave(With(browser)).Details!);
        Assert.Equal(["Von einem Chrome-Fenster fehlen die Tabs."], Notice.AfterSave(With(browser, full)).Details!);
        Assert.Null(Notice.AfterSave(With(browser with { AppId = "code.exe|" })).Details);
    }

    [Fact]
    public void ClosedProgramsAreOpenedWithoutAQuestion() => Show(stage =>
    {
        stage.Relax();
        stage.Desktop.Close(stage.Code);
        stage.Desktop.Programs["Visual Studio Code"] = () => Task.Delay(900).ContinueWith(_ => stage.Open("Visual Studio Code", "Willkommen", new(10, 10, 700, 500)));
        stage.Page<HomePage>().Start.Execute(null);
        Assert.Equal("Programme werden geöffnet …", stage.Page<HomePage>().StartText);
        Wait(700);
        stage.Shoot("26-programme-oeffnen");
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        Assert.Equal("2 Fenster angeordnet. 2 weitere minimiert.", stage.Page<HomePage>().Notice!.Text);
        Assert.True(stage.Page<HomePage>().IsActive);
    });

    [Fact]
    public void APartialStartSaysWhatIsMissingAndLeadsBack() => Show(stage =>
    {
        stage.Relax();
        stage.Desktop.Stubborn[stage.Code] = MoveResult.Refused;
        stage.Page<HomePage>().Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        var notice = stage.Page<HomePage>().Notice!;
        Assert.Equal("1 von 2 Fenstern angeordnet.", notice.Text);
        Assert.Equal(["Visual Studio Code läuft mit Administratorrechten und lässt sich nicht verschieben."], notice.Details!);
        stage.Shoot("13-teilweise");
        notice.Action!.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().Notice != notice);
        Assert.False(stage.Page<HomePage>().IsActive);
    });

    [Fact]
    public void TheListChoosesAndDeletesOnlyAfterAsking() => Show(stage =>
    {
        var service = stage.Model.Service;
        var windows = Arrangement.Capture(stage.Desktop.Read());
        service.Save("Studium", stage.Desktop.Monitors, [windows[0]]);
        service.Save("Ein ziemlich langer Name für Projektarb.", stage.Desktop.Monitors, windows);
        stage.Page<HomePage>().Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        stage.Page<HomePage>().ShowList.Execute(null);
        var list = stage.Page<ListPage>();
        Assert.False(list.Rows.Single(r => r.Name == "Programmieren").CanDelete);
        var study = list.Rows.Single(r => r.Name == "Studium");
        study.Ask.Execute(null);
        stage.Shoot("14-liste");
        stage.AssertNamed();
        study.Delete.Execute(null);
        Assert.Equal(2, service.Workspaces.Count);
        list.Rows[0].Choose.Execute(null);
        Assert.Equal("Hierher wechseln", stage.Page<HomePage>().StartText);
        stage.Shoot("15-wechseln");
    });

    [Fact]
    public void AChangedArrangementIsShownAndOnlyAppliedOnRequest() => Show(stage =>
    {
        stage.Relax();
        stage.Page<HomePage>().Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        stage.Restart();
        Assert.Equal(("Workspace aktiv", false), (stage.Page<HomePage>().Tag, stage.Page<HomePage>().CanStart));

        stage.Desktop.Drag(stage.Chrome, new(200, 100, 1000, 700));
        stage.Desktop.Minimize(stage.Code);
        stage.Restart();
        stage.Desktop.Log.Clear();
        stage.Model.Refresh();
        var home = stage.Page<HomePage>();
        Assert.Equal(("Anordnung geändert", "Erneut anwenden", true), (home.Tag, home.StartText, home.CanStart));
        Assert.Equal(["Google Chrome steht nicht mehr an seinem Platz.", "Visual Studio Code ist minimiert."], home.Changes.Order());
        Assert.False(home.Picture.IsLit);
        stage.Shoot("20-geaendert");
        stage.AssertNamed();
        Assert.Empty(stage.Desktop.Log);

        home.Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        home = stage.Page<HomePage>();
        Assert.Equal(("Workspace aktiv", false, true), (home.Tag, home.CanStart, home.Picture.IsLit));
        Assert.Empty(home.Changes);
        stage.Shoot("21-erneut-angewendet");
        home.End.Execute(null);
        Assert.True(stage.Page<EndPage>().CanRestore);
    });

    [Fact]
    public void AfterARestartOfThePcTheEndOffersOnlyWhatIsPossible() => Show(stage =>
    {
        stage.Relax();
        stage.Page<HomePage>().Start.Execute(null);
        Until(() => !stage.Model.IsBusy && stage.Page<HomePage>().HasNotice);
        stage.Desktop.Reboot();
        stage.Restart();
        Assert.Equal("Anordnung geändert", stage.Page<HomePage>().Tag);
        stage.Shoot("22-nach-neustart");
        stage.Page<HomePage>().End.Execute(null);
        Assert.False(stage.Page<EndPage>().CanRestore);
        stage.Shoot("23-beenden-nach-neustart");
    });

    [Fact]
    public void TheMenuShowsWhetherItStartsWithWindows() => Show(stage =>
    {
        var theme = new ResourceDictionary { Source = new("pack://application:,,,/PersonalOS;component/Panel/Theme.xaml") };
        var items = new StackPanel { Background = new SolidColorBrush(Color.FromRgb(0x25, 0x26, 0x31)), Width = 210, Resources = theme };
        foreach (var (text, isChecked) in new[] { ("Personal OS öffnen", false), ("Mit Windows starten", true), ("Beenden", false) }) items.Children.Add(new MenuItem { Header = text, IsCheckable = isChecked, IsChecked = isChecked });
        items.Measure(new(210, 400));
        items.Arrange(new(items.DesiredSize));
        items.UpdateLayout();
        var ticks = Descendants(items).OfType<System.Windows.Shapes.Path>().Select(p => p.Visibility).ToList();
        Assert.Equal([Visibility.Hidden, Visibility.Visible, Visibility.Hidden], ticks);
        if (Environment.GetEnvironmentVariable("SHOTS") is not { Length: > 0 } target) return;
        var image = new RenderTargetBitmap(420, (int)items.ActualHeight * 2, 192, 192, PixelFormats.Pbgra32);
        image.Render(items);
        using var file = File.Create(Path.Combine(target, "19-menue.png"));
        new PngBitmapEncoder { Frames = { BitmapFrame.Create(image) } }.Save(file);
    });

    [Fact]
    public void OtherDesksAreDrawnAsTheyStand()
    {
        var above = new MonitorInfo(@"\\?\DISPLAY#UP#1", new(200, -1080, 1920, 1080), new(200, -1080, 1920, 1080), false);
        var tall = new MonitorInfo(@"\\?\DISPLAY#TALL#1", new(1920, -300, 1080, 1920), new(1920, -300, 1080, 1920), false);
        Show(stage => stage.Shoot("16-ein-monitor"), [FakeDesktop.Main]);
        Show(stage => stage.Shoot("17-drei-monitore"), [FakeDesktop.Left, FakeDesktop.Main, tall]);
        Show(stage => stage.Shoot("18-uebereinander"), [above, FakeDesktop.Main]);

        MonitorInfo[] desk = [FakeDesktop.Left, FakeDesktop.Main, tall];
        var places = PreviewView.Arrange(LayoutPreview.Of(desk, []), 354).Screens;
        Assert.True(places[FakeDesktop.Left.Id].Right < places[FakeDesktop.Main.Id].Left);
        Assert.True(places[FakeDesktop.Main.Id].Right < places[tall.Id].Left);
        Assert.All(places.Values, p => Assert.True(p is { Left: >= -0.01, Right: <= 354.01, Top: >= 0 }));
    }
}

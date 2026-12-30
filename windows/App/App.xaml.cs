using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Net.NetworkInformation;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Threading;
using Microsoft.Win32;
using PersonalOS.Companion.Core.Cloud;
using PersonalOS.Companion.Native;
using PersonalOS.Companion.Panel;
using Forms = System.Windows.Forms;

namespace PersonalOS.Companion;

/// <summary>Lives in the notification area. There is no main window.</summary>
public partial class App : Application
{
    private Mutex? single;
    private EventWaitHandle? wake;
    private Forms.NotifyIcon? tray;
    private PanelWindow? panel;
    private PanelModel? model;
    private Connection? connection;
    private Autostart? autostart;
    private string folder = "";
    private readonly CancellationTokenSource ending = new();

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        var isAutomatic = e.Args is [.., Autostart.Argument];
        // Tests keep their data elsewhere.
        var isElsewhere = e.Args is ["--data", _, ..];
        folder = isElsewhere ? Path.GetFullPath(e.Args[1]) : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Personal OS", "Companion");
        var name = "PersonalOS.Companion" + (isElsewhere ? "." + Convert.ToHexString(System.Text.Encoding.UTF8.GetBytes(folder))[^24..] : "");
        single = new(true, $@"Local\{name}", out var isFirst);
        wake = new(false, EventResetMode.AutoReset, $@"Local\{name}.Show");
        if (!isFirst)
        {
            // It runs already. Opening the file again shows its panel.
            if (!isAutomatic) wake.Set();
            Shutdown();
            return;
        }

        DispatcherUnhandledException += (_, error) =>
        {
            Report(error.Exception);
            error.Handled = true;
        };
        TaskScheduler.UnobservedTaskException += (_, error) => Report(error.Exception);
        CultureInfo.CurrentCulture = CultureInfo.CurrentUICulture = CultureInfo.DefaultThreadCurrentCulture = new("de-DE");
        FrameworkElement.LanguageProperty.OverrideMetadata(typeof(FrameworkElement), new FrameworkPropertyMetadata(XmlLanguage.GetLanguage("de-DE")));

        var store = new Store(folder);
        var service = new CompanionService(new WindowsDesktop(), store);
        connection = new(service, new SupabaseCloud(new Vault(folder)), store, Environment.MachineName);
        connection.Failed += Report;
        model = new(service, connection);
        panel = new(model);
        using (var icon = GetResourceStream(new Uri("pack://application:,,,/Assets/PersonalOS.ico")).Stream)
            tray = new() { Icon = new(icon, Forms.SystemInformation.SmallIconSize), Text = "Personal OS", Visible = true };
        tray.MouseUp += (_, click) =>
        {
            if (click.Button == Forms.MouseButtons.Left) panel.Toggle();
            else if (click.Button == Forms.MouseButtons.Right) ShowMenu();
        };
        ThreadPool.RegisterWaitForSingleObject(wake, (_, _) => Dispatcher.BeginInvoke(panel.Open), null, -1, executeOnlyOnce: false);
        if (!isElsewhere)
        {
            autostart = new(Environment.ProcessPath!, folder);
            Try(autostart.Prepare);
            if (autostart.IsPossible) Try(() => ChromeLink.Register(Environment.ProcessPath!, folder));
        }
        // Only the one that Chrome knows. Tests have a connection of their own.
        if (!isElsewhere || Environment.GetEnvironmentVariable("PERSONAL_OS_CHROME") is { Length: > 0 }) _ = Task.Run(() => ChromeLink.Listen(service, Report, ending.Token));
        // Started by hand, something should be seen. Windows hides new symbols at first.
        if (!isAutomatic) panel.Open();
        connection.Start();
        FollowWindows();
        WatchForNewVersion(isElsewhere ? ["--data", folder, Autostart.Argument] : [Autostart.Argument], $@"Local\{name}");
    }

    /// <summary>Locked, asleep, without a network: the iPhone should learn of it at once and not only from silence.</summary>
    private void FollowWindows()
    {
        SystemEvents.SessionSwitch += (_, _) => _ = Again();
        NetworkChange.NetworkAvailabilityChanged += (_, _) => _ = Again();
        SystemEvents.PowerModeChanged += (_, change) =>
        {
            // Windows waits a moment for the answer before it sleeps.
            if (change.Mode == PowerModes.Suspend) SayGoodbye();
            else if (change.Mode == PowerModes.Resume) connection!.WakeUp();
        };
        SessionEnding += (_, _) => SayGoodbye();

        // The desktop behind the lock screen changes shortly after the message.
        async Task Again()
        {
            connection!.Wake();
            await Task.Delay(1200);
            connection.Wake();
        }
    }

    private void SayGoodbye() => Task.Run(() => connection!.Sleep(TimeSpan.FromSeconds(1.5))).Wait(TimeSpan.FromSeconds(1.8));

    /// <summary>A new version in the same place takes over by itself, but never while the panel is in use. An active session goes on.</summary>
    private void WatchForNewVersion(string[] arguments, string mutex)
    {
        var program = Environment.ProcessPath!;
        var version = new NewVersion(program);
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
        timer.Tick += (_, _) =>
        {
            if (!version.IsReady() || panel!.IsVisible || model!.IsBusy || connection!.IsExecuting) return;
            timer.Stop();
            // The new one only stays if it is the only one.
            single!.Dispose();
            try
            {
                Process.Start(new ProcessStartInfo(program, arguments) { UseShellExecute = false })!.Dispose();
                Shutdown();
            }
            catch (System.ComponentModel.Win32Exception error)
            {
                Report(error);
                single = new(true, mutex);
            }
        };
        timer.Start();
    }

    private void Try(Action change)
    {
        try { change(); }
        catch (Exception error) when (Autostart.IsRefusal(error)) { Report(error); }
    }

    private void ShowMenu()
    {
        var open = new MenuItem { Header = "Personal OS öffnen" };
        open.Click += (_, _) => panel!.Open();
        var quit = new MenuItem { Header = "Beenden" };
        quit.Click += async (_, _) =>
        {
            // Never in the middle of moving windows.
            while (model!.IsBusy || connection!.IsExecuting) await Task.Delay(50);
            tray!.Visible = false;
            SayGoodbye();
            Shutdown();
        };
        var menu = new ContextMenu { Items = { open }, Placement = PlacementMode.MousePoint, StaysOpen = false };
        if (autostart is { } start)
        {
            var withWindows = new MenuItem { Header = "Mit Windows starten", IsCheckable = true, IsEnabled = start.IsPossible };
            Try(() => withWindows.IsChecked = start.IsOn);
            withWindows.Click += (_, _) => Try(() => start.Set(withWindows.IsChecked));
            menu.Items.Add(withWindows);
        }
        menu.Items.Add(quit);
        // Without the foreground, a click elsewhere would not close it.
        menu.Opened += (_, _) =>
        {
            if (PresentationSource.FromVisual(menu) is HwndSource source) Win32.SetForegroundWindow(source.Handle);
        };
        menu.IsOpen = true;
    }

    /// <summary>Only what went wrong and where, no window titles.</summary>
    private void Report(Exception error)
    {
        try
        {
            Directory.CreateDirectory(folder);
            File.AppendAllText(Path.Combine(folder, "fehler.log"), $"{DateTime.Now:s} {error}\n\n");
        }
        catch (IOException) { }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        ending.Cancel();
        tray?.Dispose();
        single?.Dispose();
        base.OnExit(e);
    }
}

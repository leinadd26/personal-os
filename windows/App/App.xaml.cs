using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using System.Windows.Markup;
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
    private string folder = "";

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        // Tests keep their data elsewhere.
        var isElsewhere = e.Args is ["--data", _];
        folder = isElsewhere ? Path.GetFullPath(e.Args[1]) : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Personal OS", "Companion");
        var name = "PersonalOS.Companion" + (isElsewhere ? "." + Convert.ToHexString(System.Text.Encoding.UTF8.GetBytes(folder))[^24..] : "");
        single = new(true, $@"Local\{name}", out var isFirst);
        wake = new(false, EventResetMode.AutoReset, $@"Local\{name}.Show");
        if (!isFirst)
        {
            // It runs already. Opening the file again shows its panel.
            wake.Set();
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

        model = new(new CompanionService(new WindowsDesktop(), new Store(folder)));
        panel = new(model);
        using (var icon = GetResourceStream(new Uri("pack://application:,,,/Assets/PersonalOS.ico")).Stream)
            tray = new() { Icon = new(icon, Forms.SystemInformation.SmallIconSize), Text = "Personal OS", Visible = true };
        tray.MouseUp += (_, click) =>
        {
            if (click.Button == Forms.MouseButtons.Left) panel.Toggle();
            else if (click.Button == Forms.MouseButtons.Right) ShowMenu();
        };
        ThreadPool.RegisterWaitForSingleObject(wake, (_, _) => Dispatcher.BeginInvoke(panel.Open), null, -1, executeOnlyOnce: false);
        // Started by hand, so something should be seen. Windows hides new symbols at first.
        panel.Open();
    }

    private void ShowMenu()
    {
        var open = new MenuItem { Header = "Personal OS öffnen" };
        open.Click += (_, _) => panel!.Open();
        var quit = new MenuItem { Header = "Beenden" };
        quit.Click += async (_, _) =>
        {
            // Never in the middle of moving windows.
            while (model!.IsBusy) await Task.Delay(50);
            Shutdown();
        };
        var menu = new ContextMenu { Items = { open, quit }, Placement = PlacementMode.MousePoint, StaysOpen = false };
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
        tray?.Dispose();
        single?.Dispose();
        base.OnExit(e);
    }
}

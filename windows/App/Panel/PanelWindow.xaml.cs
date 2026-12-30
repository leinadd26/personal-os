using System.Diagnostics;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Win32;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Panel;

/// <summary>The panel above the notification area. It opens at the main monitor and leaves with a click elsewhere.</summary>
public partial class PanelWindow : Window
{
    private const double CardWidth = 392, Shadow = 24, Air = 12;
    private readonly PanelModel model;
    private readonly DispatcherTimer displayChange;
    private readonly Stopwatch sinceClosing = Stopwatch.StartNew();
    private bool isOpen;

    public PanelWindow(PanelModel model)
    {
        this.model = model;
        InitializeComponent();
        Host.Direction = () => model.Direction;
        DataContext = model;
        Deactivated += (_, _) => { if (!model.IsBusy) Close(givesFocus: false); };
        PreviewKeyDown += (_, key) =>
        {
            if (key.Key != Key.Escape) return;
            key.Handled = true;
            if (!model.GoBack()) Close(givesFocus: true);
        };
        model.PropertyChanged += (_, change) =>
        {
            // While windows were moving, the panel stayed open whatever happened around it.
            if (change.PropertyName == nameof(PanelModel.IsBusy) && !model.IsBusy && isOpen) Activate();
        };
        displayChange = new(TimeSpan.FromMilliseconds(600), DispatcherPriority.Normal, (_, _) =>
        {
            displayChange!.Stop();
            if (!isOpen) return;
            MoveToCorner();
            model.Refresh();
        }, Dispatcher);
        displayChange.Stop();
        SystemEvents.DisplaySettingsChanged += DisplayChanged;
        Closed += (_, _) => SystemEvents.DisplaySettingsChanged -= DisplayChanged;
    }

    /// <summary>Several of these arrive while Windows rearranges the monitors. Only the last one counts.</summary>
    private void DisplayChanged(object? sender, EventArgs e) => Dispatcher.BeginInvoke(() =>
    {
        displayChange.Stop();
        displayChange.Start();
    });

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        var window = new WindowInteropHelper(this).Handle;
        // Not in Alt+Tab.
        Win32.SetWindowLong(window, -20, Win32.GetWindowLong(window, -20) | 0x80);
    }

    public void Toggle()
    {
        // The click on the symbol has just closed the panel by taking the focus away.
        if (isOpen) Close(givesFocus: true);
        else if (sinceClosing.ElapsedMilliseconds > 250) Open();
    }

    public void Open()
    {
        if (isOpen)
        {
            Activate();
            return;
        }
        isOpen = true;
        model.Refresh();
        Card.IsHitTestVisible = true;
        if (!IsVisible)
        {
            Card.Put(OpacityProperty, 0);
            CardShift.Put(TranslateTransform.YProperty, 18);
            CardScale.Put(ScaleTransform.ScaleXProperty, 0.97);
            CardScale.Put(ScaleTransform.ScaleYProperty, 0.97);
        }
        new WindowInteropHelper(this).EnsureHandle();
        MoveToCorner();
        Show();
        MoveToCorner();
        Activate();
        Win32.SetForegroundWindow(new WindowInteropHelper(this).Handle);
        Card.To(OpacityProperty, 1, 160);
        CardShift.To(TranslateTransform.YProperty, 0, 380);
        CardScale.To(ScaleTransform.ScaleXProperty, 1, 380);
        CardScale.To(ScaleTransform.ScaleYProperty, 1, 380);
    }

    private void Close(bool givesFocus)
    {
        if (!isOpen) return;
        isOpen = false;
        sinceClosing.Restart();
        Card.IsHitTestVisible = false;
        if (givesFocus && model.FrontWindow is { } front) WindowsDesktop.Focus(front);
        CardShift.To(TranslateTransform.YProperty, 10, 130, Motion.Leave);
        Card.To(OpacityProperty, 0, 130, Motion.Leave, then: () => { if (!isOpen) Hide(); });
    }

    /// <summary>In physical pixels, because every monitor has its own scale.</summary>
    private void MoveToCorner()
    {
        var monitor = Monitors.Primary(WindowsDesktop.ReadMonitors());
        var (area, scale) = (monitor.WorkArea, monitor.Scale);
        int width = (int)Math.Ceiling((CardWidth + 2 * Shadow) * scale), edge = (int)Math.Round((Air - Shadow) * scale);
        var height = Math.Min(area.Height, (int)(820 * scale));
        Win32.SetWindowPos(new WindowInteropHelper(this).Handle, 0, area.Right - width - edge, area.Bottom - height - edge, width, height, 4 | 0x10);
        Host.MaxHeight = Math.Max(200, height / scale - 2 * Shadow - 60);
    }
}

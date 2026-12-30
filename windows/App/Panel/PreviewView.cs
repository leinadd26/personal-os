using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;

namespace PersonalOS.Companion.Panel;

/// <summary>
/// The monitors as they stand on the desk, with their windows. Windows are the same elements all the time and
/// move when the arrangement changes, even from one monitor to the other.
/// </summary>
public sealed class PreviewView : Canvas
{
    public static readonly DependencyProperty PictureProperty = DependencyProperty.Register(
        nameof(Picture), typeof(Picture), typeof(PreviewView), new(null, (view, _) => ((PreviewView)view).Update(isAnimated: true)));

    private const double Gap = 10, Bezel = 3, StandHeight = 10, NameHeight = 21, MaxScreenHeight = 148;

    private readonly Dictionary<Guid, Pane> panes = [];
    private readonly Dictionary<string, Screen> screens = [];

    public Picture? Picture { get => (Picture?)GetValue(PictureProperty); set => SetValue(PictureProperty, value); }

    protected override Size MeasureOverride(Size available)
    {
        base.MeasureOverride(available);
        var width = double.IsInfinity(available.Width) ? 354 : available.Width;
        return new(width, Picture is null ? 0 : Arrange(Picture.Layout, width).Height);
    }

    protected override void OnRenderSizeChanged(SizeChangedInfo info)
    {
        base.OnRenderSizeChanged(info);
        if (info.WidthChanged) Update(isAnimated: false);
    }

    /// <summary>Everything to scale. Between neighbours a little air, below each one room for its stand and name.</summary>
    internal static (Dictionary<string, Rect> Screens, double Height) Arrange(LayoutPreview layout, double width)
    {
        var all = layout.Monitors;
        if (all.Count == 0) return ([], 0);
        var bounds = all.Select(m => new Rect(m.Bounds.X, m.Bounds.Y, m.Bounds.Width, m.Bounds.Height)).ToList();
        // How many stand to the left or above decides how many gaps lie before a monitor.
        int Before(int index, Func<Rect, Rect, bool> isBefore) => bounds.Where((b, i) => i != index && isBefore(b, bounds[index]))
            .Select(b => 1 + Before(bounds.IndexOf(b), isBefore)).DefaultIfEmpty(0).Max();
        var columns = bounds.Select((_, i) => Before(i, (a, b) => a.Right <= b.Left + 1 && a.Top < b.Bottom && a.Bottom > b.Top)).ToList();
        var rows = bounds.Select((_, i) => Before(i, (a, b) => a.Bottom <= b.Top + 1 && a.Left < b.Right && a.Right > b.Left)).ToList();
        double left = bounds.Min(b => b.Left), top = bounds.Min(b => b.Top);
        double wide = bounds.Max(b => b.Right) - left, high = bounds.Max(b => b.Bottom) - top;
        var scale = Math.Min((width - columns.Max() * Gap) / wide, (all.Count == 1 ? 132 : MaxScreenHeight) * (1 + rows.Max() * 0.6) / high);
        var margin = (width - columns.Max() * Gap - wide * scale) / 2;
        var result = new Dictionary<string, Rect>();
        for (var i = 0; i < all.Count; i++)
            result[all[i].Id] = new(margin + (bounds[i].Left - left) * scale + columns[i] * Gap,
                1 + (bounds[i].Top - top) * scale + rows[i] * (StandHeight + NameHeight + 6), bounds[i].Width * scale, bounds[i].Height * scale);
        return (result, result.Values.Max(r => r.Bottom) + StandHeight + NameHeight);
    }

    private void Update(bool isAnimated)
    {
        InvalidateMeasure();
        if (Picture is not { } picture || ActualWidth == 0) return;
        isAnimated &= panes.Count + screens.Count > 0;
        var places = Arrange(picture.Layout, ActualWidth).Screens;

        foreach (var id in screens.Keys.Where(id => !places.ContainsKey(id)).ToList())
        {
            Children.Remove(screens[id]);
            screens.Remove(id);
        }
        foreach (var monitor in picture.Layout.Monitors)
        {
            if (!screens.TryGetValue(monitor.Id, out var screen)) Children.Add(screens[monitor.Id] = screen = new());
            screen.Show(monitor, places[monitor.Id], picture.IsLit);
        }

        var windows = picture.Layout.Monitors.SelectMany(m => m.Windows.Select(w => (Monitor: m, Window: w))).ToList();
        foreach (var id in panes.Keys.Where(id => windows.All(w => w.Window.Id != id)).ToList())
        {
            var pane = panes[id];
            panes.Remove(id);
            if (isAnimated) pane.Leave(() => Children.Remove(pane));
            else Children.Remove(pane);
        }
        for (var i = 0; i < windows.Count; i++)
        {
            var (monitor, window) = windows[i];
            var screen = places[monitor.Id];
            var glass = new Rect(screen.X + Bezel, screen.Y + Bezel, Math.Max(1, screen.Width - 2 * Bezel), Math.Max(1, screen.Height - 2 * Bezel));
            var place = new Rect(glass.X + window.Frame.X * glass.Width + 1, glass.Y + window.Frame.Y * glass.Height + 1,
                Math.Max(4, window.Frame.Width * glass.Width - 2), Math.Max(4, window.Frame.Height * glass.Height - 2));
            var isNew = !panes.TryGetValue(window.Id, out var pane);
            if (isNew) Children.Add(panes[window.Id] = pane = new(window.Name, picture.Apps.GetValueOrDefault(window.Id)));
            SetZIndex(pane!, 10 + i);
            if (isNew) pane!.Appear(place, isAnimated);
            else pane!.Move(place, isAnimated, delay: i * 35);
        }
        AutomationProperties.SetName(this, string.Join(". ", picture.Layout.Monitors.Select(m =>
            $"{m.Name}: {(m.Windows.Count == 0 ? "frei" : string.Join(", ", m.Windows.Select(w => w.Name).Distinct()))}")));
    }

    protected override AutomationPeer OnCreateAutomationPeer() => new Peer(this);

    private sealed class Peer(PreviewView view) : FrameworkElementAutomationPeer(view)
    {
        protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Image;
        // The name says it all.
        protected override List<AutomationPeer> GetChildrenCore() => [];
    }

    private static Brush Vertical(string top, string bottom) => Frozen(new LinearGradientBrush(
        (Color)ColorConverter.ConvertFromString(top), (Color)ColorConverter.ConvertFromString(bottom), 90));

    private static Brush Solid(string color) => Frozen(new SolidColorBrush((Color)ColorConverter.ConvertFromString(color)));

    private static Brush Frozen(Brush brush)
    {
        brush.Freeze();
        return brush;
    }

    /// <summary>One monitor: glass, stand and name. It glows while its workspace is active.</summary>
    private sealed class Screen : Canvas
    {
        private readonly Rectangle glow = new() { RadiusX = 9, RadiusY = 9, Fill = Solid("#8F87FF"), Opacity = 0, Effect = new BlurEffect { Radius = 26, RenderingBias = RenderingBias.Performance } };
        private readonly Rectangle glass = new() { RadiusX = 8, RadiusY = 8, Fill = Solid("#10121C"), Stroke = Solid("#5B5E7A"), StrokeThickness = 1 };
        private readonly Rectangle edge = new() { RadiusX = 8, RadiusY = 8, Stroke = Solid("#A29BFF"), StrokeThickness = 1.2, Opacity = 0 };
        private readonly Path stand = new() { Data = Geometry.Parse("M10,0 L17,0 18,5 27,7 27,8.5 0,8.5 0,7 9,5 Z"), Fill = Vertical("#5A5C70", "#8E91A6") };
        private readonly TextBlock name = new() { FontSize = 11.5, Foreground = Solid("#ABACBD"), TextAlignment = TextAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };

        public Screen()
        {
            foreach (var part in new UIElement[] { glow, glass, edge, stand, name }) Children.Add(part);
            IsHitTestVisible = false;
        }

        public void Show(MonitorPreview monitor, Rect place, bool isLit)
        {
            foreach (var part in new[] { glow, glass, edge })
            {
                (part.Width, part.Height) = (place.Width, place.Height);
                SetLeft(part, place.X);
                SetTop(part, place.Y);
            }
            SetLeft(stand, place.X + place.Width / 2 - 13.5);
            SetTop(stand, place.Bottom + 1);
            name.Text = monitor.Name;
            name.Width = place.Width;
            SetLeft(name, place.X);
            SetTop(name, place.Bottom + StandHeight + 3);
            glow.To(OpacityProperty, isLit ? 0.34 : 0, 600);
            edge.To(OpacityProperty, isLit ? 1 : 0, 400);
        }
    }

    private sealed class Pane : Border
    {
        private readonly Image icon = new() { Stretch = Stretch.Uniform };
        private readonly TextBlock name;
        private readonly ScaleTransform scale = new(1, 1);
        private readonly TranslateTransform shift = new();

        public Pane(string appName, string? appPath)
        {
            var app = appPath is null ? new(null, Colors.SlateBlue) : AppIcons.Of(appPath);
            CornerRadius = new(5);
            Background = Frozen(new LinearGradientBrush(Shade(app.Tint, 0.46), Shade(app.Tint, 0.22), 45));
            BorderBrush = Frozen(new SolidColorBrush(Color.FromArgb(0x24, 255, 255, 255)));
            BorderThickness = new(0.75);
            IsHitTestVisible = false;
            ClipToBounds = true;
            icon.Source = app.Image;
            RenderOptions.SetBitmapScalingMode(icon, BitmapScalingMode.HighQuality);
            name = new()
            {
                Text = appName, FontSize = 11.5, FontWeight = FontWeights.Medium, Foreground = Solid("#EEEEFD"), Margin = new(5, 5, 5, 0),
                TextAlignment = TextAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis,
            };
            Child = new StackPanel { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, Children = { icon, name } };
            RenderTransformOrigin = new(0.5, 0.5);
            RenderTransform = new TransformGroup { Children = { scale, shift } };
        }

        /// <summary>The program's colour on the panel's dark ground.</summary>
        private static Color Shade(Color tint, double strength)
        {
            static byte Mix(byte ground, byte color, double t) => (byte)(ground + (color - ground) * t);
            return Color.FromRgb(Mix(0x1E, tint.R, strength), Mix(0x20, tint.G, strength), Mix(0x36, tint.B, strength));
        }

        public void Appear(Rect place, bool isAnimated)
        {
            Move(place, isAnimated: false);
            if (!isAnimated) return;
            Opacity = 0;
            (scale.ScaleX, scale.ScaleY) = (0.86, 0.86);
            this.To(OpacityProperty, 1, 240, delay: 60);
            scale.To(ScaleTransform.ScaleXProperty, 1, 420, Motion.Land, 60);
            scale.To(ScaleTransform.ScaleYProperty, 1, 420, Motion.Land, 60);
        }

        public void Move(Rect place, bool isAnimated, int delay = 0)
        {
            icon.Width = icon.Height = Math.Clamp(Math.Min(place.Width, place.Height) * 0.34, 9, 26);
            name.Visibility = place is { Width: > 58, Height: > 50 } ? Visibility.Visible : Visibility.Collapsed;
            foreach (var (property, value) in new[] { (LeftProperty, place.X), (TopProperty, place.Y), (WidthProperty, place.Width), (HeightProperty, place.Height) })
            {
                // Sizes must not overshoot, only positions do.
                if (isAnimated) this.To(property, value, 480, property == LeftProperty || property == TopProperty ? Motion.Land : Motion.Settle, delay);
                else this.Put(property, value);
            }
        }

        /// <summary>Sinks away, as windows do when they are minimized.</summary>
        public void Leave(Action then)
        {
            scale.To(ScaleTransform.ScaleXProperty, 0.7, 260, Motion.Leave);
            scale.To(ScaleTransform.ScaleYProperty, 0.7, 260, Motion.Leave);
            shift.To(TranslateTransform.YProperty, 26, 260, Motion.Leave);
            this.To(OpacityProperty, 0, 230, Motion.Leave, then: then);
        }
    }
}

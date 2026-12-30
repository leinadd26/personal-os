using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;

namespace PersonalOS.Companion.Panel;

/// <summary>Moves from page to page. The old one leaves first, then the height and the new one follow in one movement.</summary>
public sealed class PageHost : Grid
{
    public static readonly DependencyProperty PageProperty = DependencyProperty.Register(
        nameof(Page), typeof(object), typeof(PageHost), new(null, (host, change) => ((PageHost)host).Change(change.NewValue)));

    private ContentPresenter? shown;

    public PageHost() => ClipToBounds = true;

    public object? Page { get => GetValue(PageProperty); set => SetValue(PageProperty, value); }

    /// <summary>1 deeper inside, -1 back.</summary>
    public Func<int>? Direction { get; set; }

    private void Change(object? page)
    {
        var old = shown;
        var direction = Direction?.Invoke() ?? 0;
        shown = new ContentPresenter { Content = page, VerticalAlignment = VerticalAlignment.Top };
        Children.Add(shown);
        if (old is null || ActualHeight == 0 || direction == 0 || Motion.IsReduced)
        {
            if (old is not null) Children.Remove(old);
            BeginAnimation(HeightProperty, null);
            Height = double.NaN;
            return;
        }

        old.IsHitTestVisible = false;
        old.RenderTransform = new TranslateTransform();
        old.RenderTransform.To(TranslateTransform.XProperty, -18 * direction, 130, Motion.Leave);
        old.To(OpacityProperty, 0, 90, Motion.Leave, then: () => Children.Remove(old));

        var move = new TranslateTransform(26 * direction, 0);
        shown.RenderTransform = move;
        shown.Opacity = 0;
        // Only once the old one is gone, so that the two are never read on top of each other.
        shown.To(OpacityProperty, 1, 260, delay: 90);
        move.To(TranslateTransform.XProperty, 0, 420, delay: 90);

        var arriving = shown;
        var from = ActualHeight;
        this.Put(HeightProperty, from);
        // Its height is known once its template has been applied.
        Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () =>
        {
            if (shown != arriving) return;
            arriving.Measure(new(ActualWidth, double.PositiveInfinity));
            this.To(HeightProperty, arriving.DesiredSize.Height, 420, then: () =>
            {
                if (shown == arriving) this.Put(HeightProperty, double.NaN);
            });
        });
    }
}

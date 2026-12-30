using System.Windows;
using System.Windows.Media.Animation;

namespace PersonalOS.Companion.Panel;

/// <summary>One set of curves for the whole panel. Windows' setting for less movement switches them off.</summary>
public static class Motion
{
    /// <summary>Tests decide for themselves.</summary>
    internal static bool? Override { get; set; }

    public static bool IsReduced => Override ?? !SystemParameters.ClientAreaAnimation;

    /// <summary>Quick at first, long in arriving.</summary>
    public static readonly IEasingFunction Settle = Frozen(new ExponentialEase { EasingMode = EasingMode.EaseOut, Exponent = 6 });
    public static readonly IEasingFunction Leave = Frozen(new CubicEase { EasingMode = EasingMode.EaseIn });
    /// <summary>Slightly too far and back, for windows landing in their place.</summary>
    public static readonly IEasingFunction Land = Frozen(new BackEase { EasingMode = EasingMode.EaseOut, Amplitude = 0.22 });

    public static int Time(int milliseconds) => IsReduced ? 0 : milliseconds;

    /// <summary>Always continues from where the value is right now, so that a change midway never jumps.</summary>
    public static void To(this IAnimatable target, DependencyProperty property, double value, int milliseconds, IEasingFunction? easing = null, int delay = 0, Action? then = null)
    {
        if (IsReduced)
        {
            target.BeginAnimation(property, null);
            ((DependencyObject)target).SetValue(property, value);
            then?.Invoke();
            return;
        }
        var animation = new DoubleAnimation(value, TimeSpan.FromMilliseconds(milliseconds))
        {
            EasingFunction = easing ?? Settle, BeginTime = TimeSpan.FromMilliseconds(delay),
        };
        if (then is not null) animation.Completed += (_, _) => then();
        target.BeginAnimation(property, animation, HandoffBehavior.SnapshotAndReplace);
    }

    /// <summary>Sets a starting value without animating.</summary>
    public static void Put(this IAnimatable target, DependencyProperty property, double value)
    {
        target.BeginAnimation(property, null);
        ((DependencyObject)target).SetValue(property, value);
    }

    private static IEasingFunction Frozen(EasingFunctionBase easing)
    {
        easing.Freeze();
        return easing;
    }
}

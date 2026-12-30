using System.Windows;
using System.Windows.Input;
using System.Windows.Threading;

namespace PersonalOS.Companion.Panel;

/// <summary>Gives a field the keyboard as soon as its page is there.</summary>
public static class FirstFocus
{
    public static readonly DependencyProperty IsOnProperty = DependencyProperty.RegisterAttached("IsOn", typeof(bool), typeof(FirstFocus), new(false, (target, _) =>
    {
        var field = (FrameworkElement)target;
        field.Loaded += (_, _) => field.Dispatcher.BeginInvoke(DispatcherPriority.Input, () => Keyboard.Focus(field));
    }));

    public static bool GetIsOn(DependencyObject target) => (bool)target.GetValue(IsOnProperty);
    public static void SetIsOn(DependencyObject target, bool value) => target.SetValue(IsOnProperty, value);
}

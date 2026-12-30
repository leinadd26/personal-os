using PersonalOS.Companion.Native;

namespace PersonalOS.Companion;

public static class Program
{
    [STAThread]
    public static void Main(string[] arguments)
    {
        // Chrome starts the same file for its extension. That one has no window and no symbol.
        if (ChromeLink.IsStartedByChrome(arguments)) ChromeLink.Pass().GetAwaiter().GetResult();
        else App.Main();
    }
}

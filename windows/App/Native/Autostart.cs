using System.IO;
using System.Security;
using Microsoft.Win32;

namespace PersonalOS.Companion.Native;

/// <summary>
/// Opens the companion when the user signs in, through the same entry that Windows shows under "Autostart".
/// Only for this user, without administrator rights.
/// </summary>
public sealed class Autostart(string program, string folder, string root = @"Software\Microsoft\Windows\CurrentVersion")
{
    /// <summary>Then the panel stays closed.</summary>
    public const string Argument = "--autostart";
    private const string Name = "Personal OS";

    private readonly string run = root + @"\Run", approved = root + @"\Explorer\StartupApproved\Run", marker = Path.Combine(folder, "autostart.eingerichtet");

    private string Command => $"\"{program}\" {Argument}";

    /// <summary>Opened from inside the ZIP it lies in a temporary folder that is gone at the next start.</summary>
    public bool IsPossible => !Path.GetFullPath(program).StartsWith(Path.GetFullPath(Path.GetTempPath()), StringComparison.OrdinalIgnoreCase);

    public bool IsOn
    {
        get
        {
            using var entries = Registry.CurrentUser.OpenSubKey(run);
            // Switched off in the settings or the task manager, the entry stays and an odd number is noted beside it.
            using var decisions = Registry.CurrentUser.OpenSubKey(approved);
            return entries?.GetValue(Name) is string && !(decisions?.GetValue(Name) is byte[] { Length: > 0 } decision && decision[0] % 2 == 1);
        }
    }

    /// <summary>On from the first time. After that only the user decides, and the entry follows the program to its folder.</summary>
    public void Prepare()
    {
        if (!IsPossible) return;
        if (File.Exists(marker))
        {
            using var entries = Registry.CurrentUser.OpenSubKey(run, writable: true);
            if (entries?.GetValue(Name) is string command && command != Command) entries.SetValue(Name, Command);
            return;
        }
        Set(true);
        Directory.CreateDirectory(folder);
        File.WriteAllText(marker, "");
    }

    public void Set(bool isOn)
    {
        using var entries = Registry.CurrentUser.CreateSubKey(run);
        if (isOn) entries.SetValue(Name, Command);
        else entries.DeleteValue(Name, throwOnMissingValue: false);
        using var decisions = Registry.CurrentUser.OpenSubKey(approved, writable: true);
        decisions?.DeleteValue(Name, throwOnMissingValue: false);
    }

    /// <summary>What a locked-down PC answers. The companion works without it.</summary>
    public static bool IsRefusal(Exception error) => error is UnauthorizedAccessException or SecurityException or IOException;
}

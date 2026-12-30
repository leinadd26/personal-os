using Microsoft.Win32;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

/// <summary>In a key of its own, never in the real list of programs that start with Windows.</summary>
public sealed class AutostartTests : IDisposable
{
    private const string Program = @"D:\Eigene Programme\Personal OS\PersonalOS.exe";
    private readonly string root = @"Software\PersonalOS.Tests\" + Guid.NewGuid().ToString("N");
    private readonly TemporaryFolder folder = new();

    public void Dispose()
    {
        Registry.CurrentUser.DeleteSubKeyTree(root, throwOnMissingSubKey: false);
        folder.Dispose();
    }

    private Autostart At(string program = Program) => new(program, folder.Path, root);

    private string? Entry
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(root + @"\Run");
            return key?.GetValue("Personal OS") as string;
        }
    }

    [Fact]
    public void IsOnFromTheFirstTimeAndStaysOffOnceSwitchedOff()
    {
        Assert.False(At().IsOn);
        At().Prepare();
        Assert.True(At().IsOn);
        Assert.Equal($"\"{Program}\" --autostart", Entry);
        At().Set(false);
        At().Prepare();
        Assert.False(At().IsOn);
        Assert.Null(Entry);
    }

    [Fact]
    public void FollowsTheProgramToItsNewFolder()
    {
        At().Prepare();
        At(@"D:\Neu\PersonalOS.exe").Prepare();
        Assert.Equal("\"D:\\Neu\\PersonalOS.exe\" --autostart", Entry);
    }

    [Fact]
    public void SwitchedOffInWindowsItStaysOffUntilSwitchedOnHere()
    {
        At().Prepare();
        using (var decisions = Registry.CurrentUser.CreateSubKey(root + @"\Explorer\StartupApproved\Run")) decisions.SetValue("Personal OS", new byte[] { 3, 0, 0, 0 });
        At().Prepare();
        Assert.False(At().IsOn);
        At().Set(true);
        Assert.True(At().IsOn);
    }

    [Fact]
    public void NeverPointsIntoATemporaryFolder()
    {
        var inside = At(Path.Combine(Path.GetTempPath(), "Temp1_PersonalOS.zip", "PersonalOS.exe"));
        inside.Prepare();
        Assert.False(inside.IsPossible);
        Assert.Null(Entry);
        // Unpacked properly afterwards, it is still set up.
        At().Prepare();
        Assert.True(At().IsOn);
    }
}

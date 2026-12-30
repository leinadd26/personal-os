using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

public sealed class NewVersionTests : IDisposable
{
    private readonly TemporaryFolder folder = new();
    private string Program => Path.Combine(folder.Path, "PersonalOS.exe");

    public NewVersionTests()
    {
        Directory.CreateDirectory(folder.Path);
        File.WriteAllText(Program, "MZ old");
    }

    public void Dispose() => folder.Dispose();

    [Fact]
    public void OnlyAnotherRestingProgramCounts()
    {
        var version = new NewVersion(Program);
        Assert.False(version.IsReady());
        Assert.False(version.IsReady());

        File.Move(Program, Program + ".alt");
        Assert.False(version.IsReady());
        Assert.False(version.IsReady());

        using (var writing = new FileStream(Program, FileMode.Create, FileAccess.Write, FileShare.ReadWrite))
        {
            writing.Write("MZ newer"u8);
            writing.Flush();
            Assert.False(version.IsReady());
            Assert.False(version.IsReady());
        }
        version.IsReady();
        Assert.True(version.IsReady());
    }

    [Fact]
    public void AnythingElseInItsPlaceIsLeftAlone()
    {
        var version = new NewVersion(Program);
        File.WriteAllText(Program, "not a program");
        version.IsReady();
        Assert.False(version.IsReady());
    }
}

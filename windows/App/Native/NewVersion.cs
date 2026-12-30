using System.IO;

namespace PersonalOS.Companion.Native;

/// <summary>Notices that another version was put in the place of the running program.</summary>
public sealed class NewVersion(string program)
{
    private readonly (DateTime, long)? own = Read(program);
    private (DateTime, long)? seen;

    /// <summary>Only once the file rests: the same twice in a row, and nobody is writing to it any more.</summary>
    public bool IsReady()
    {
        var now = Read(program);
        var isResting = now is not null && now == seen;
        seen = now;
        return isResting && own is not null && now != own && IsComplete();
    }

    private bool IsComplete()
    {
        try
        {
            using var file = new FileStream(program, FileMode.Open, FileAccess.Read, FileShare.Read);
            return file.ReadByte() == 'M' && file.ReadByte() == 'Z';
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { return false; }
    }

    private static (DateTime, long)? Read(string path)
    {
        var file = new FileInfo(path);
        return file.Exists ? (file.LastWriteTimeUtc, file.Length) : null;
    }
}

using System.IO;
using System.Security.Cryptography;
using PersonalOS.Companion.Core.Cloud;

namespace PersonalOS.Companion.Native;

/// <summary>The session, encrypted by Windows for this user on this PC. Copied elsewhere the file is worthless.</summary>
public sealed class Vault(string folder) : IVault
{
    private static readonly byte[] Purpose = "PersonalOS.Companion.Session"u8.ToArray();
    private string PathOfFile => Path.Combine(folder, "anmeldung.bin");

    public byte[]? Load()
    {
        try { return File.Exists(PathOfFile) ? ProtectedData.Unprotect(File.ReadAllBytes(PathOfFile), Purpose, DataProtectionScope.CurrentUser) : null; }
        catch (Exception error) when (error is CryptographicException or IOException or UnauthorizedAccessException) { return null; }
    }

    public void Save(byte[]? secret)
    {
        if (secret is null)
        {
            File.Delete(PathOfFile);
            return;
        }
        Directory.CreateDirectory(folder);
        var draft = PathOfFile + ".neu";
        File.WriteAllBytes(draft, ProtectedData.Protect(secret, Purpose, DataProtectionScope.CurrentUser));
        File.Move(draft, PathOfFile, overwrite: true);
    }
}

namespace PersonalOS.Companion.Core.Cloud;

/// <summary>What the connection remembers on this PC. No password and no token: those are in the vault.</summary>
/// <param name="Device">Random, made once for this installation.</param>
/// <param name="Allowed">The account that may control this PC. Null without permission.</param>
/// <param name="IsLeaving">Signed out here, but the server hasn't heard of it yet.</param>
public sealed record ConnectionFile(Guid Device, Guid? Allowed, bool IsLeaving, IReadOnlyDictionary<Guid, AccountLinks> Accounts);

/// <summary>Per account, so that two of them never share an entry. Stays after signing out, so that signing in again makes no copies.</summary>
/// <param name="Library">The library ID of each linked workspace.</param>
/// <param name="Private">Workspaces that stay on this PC.</param>
public sealed record AccountLinks(IReadOnlyDictionary<Guid, string> Library, IReadOnlyList<Guid> Private)
{
    public static readonly AccountLinks None = new(new Dictionary<Guid, string>(), []);
}

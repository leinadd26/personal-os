namespace PersonalOS.Companion.Core.Cloud;

public sealed record CloudAccount(Guid Id, string Email);

public enum CloudFailure
{
    Offline,
    WrongCredentials,
    /// <summary>The session has ended. Only signing in again helps.</summary>
    SignedOut,
    /// <summary>This sign-in is not the one the PC was connected with.</summary>
    Denied,
    /// <summary>The database has not been extended for PCs yet.</summary>
    NotPrepared,
    Rejected,
}

public sealed class CloudException(CloudFailure failure, string message = "") : Exception($"{failure} {message}".Trim())
{
    public CloudFailure Failure { get; } = failure;
}

/// <summary>A workspace as the library on iPad and iPhone knows it.</summary>
public sealed record LibraryEntry(string Id, string Name, string Symbol = "display", bool IsArchived = false);

public enum PcState { Ready, Locked, Offline }

/// <summary>What is true on this PC right now.</summary>
/// <param name="Workspace">By its library ID. Null beside a session if the active one is not shared.</param>
public sealed record PcStatus(PcState State, string? Workspace = null, Guid? Session = null, bool IsChanged = false, bool CanRestore = false);

public enum RemoteAction { Start, Switch, EndRestore, EndKeep }

/// <summary>Something the iPhone has asked for. Nothing else can be asked for.</summary>
public sealed record RemoteCommand(Guid Request, RemoteAction Action, string? Workspace, int? Revision, Guid? Session);

public enum RemoteStatus { Done, Partial, Refused, Failed }

public enum RemoteReason { Locked, Busy, Outdated, Choice, MissingWindows, MissingMonitor, NothingToRestore, NotShared, TooLate, Error }

public sealed record RemoteResult(RemoteStatus Status, RemoteReason? Reason = null, int Arranged = 0, int Total = 0);

public enum CloudEvent
{
    /// <summary>Changes are reported from now on. Earlier ones may have been missed.</summary>
    Listening,
    Command,
    Library,
}

/// <summary>The seam to the server. What the PC says goes through functions that check who is speaking.</summary>
public interface ICloud
{
    /// <summary>The account of the stored session, also without a connection.</summary>
    CloudAccount? Account { get; }

    Task<CloudAccount> SignIn(string email, string password, CancellationToken stop = default);
    /// <summary>Ends the session here, and on the server if it can be reached.</summary>
    Task SignOut(CancellationToken stop = default);

    /// <returns>The previews the server has of this PC, with their revisions.</returns>
    Task<IReadOnlyDictionary<string, int>> Connect(Guid device, string name, CancellationToken stop = default);
    /// <summary>Takes back status, permission and previews.</summary>
    Task Disconnect(Guid device, CancellationToken stop = default);
    /// <param name="number">Grows with every report. An overtaken one is ignored.</param>
    /// <returns>Whether a command is waiting.</returns>
    Task<bool> Report(Guid device, long number, PcStatus status, CancellationToken stop = default);
    /// <summary>Takes over the one open command. Never the same one twice.</summary>
    Task<RemoteCommand?> Claim(Guid device, CancellationToken stop = default);
    Task Finish(Guid device, Guid request, RemoteResult result, long number, PcStatus status, CancellationToken stop = default);
    Task Share(Guid device, string workspace, int revision, LayoutPreview layout, CancellationToken stop = default);
    Task Unshare(Guid device, string workspace, CancellationToken stop = default);

    Task<IReadOnlyList<LibraryEntry>> ReadLibrary(CancellationToken stop = default);
    /// <summary>Adds an entry and never changes one.</summary>
    /// <returns>False if the ID exists already.</returns>
    Task<bool> AddToLibrary(LibraryEntry entry, CancellationToken stop = default);

    /// <summary>Changes only the name of an entry, and only if nobody else changes it at the same moment.</summary>
    /// <returns>False if it is gone or can't be read.</returns>
    Task<bool> RenameInLibrary(string id, string name, CancellationToken stop = default);

    /// <summary>Listens until the connection breaks or it is stopped. Events are only a reason to ask.</summary>
    Task Listen(Guid device, Action<CloudEvent> onEvent, CancellationToken stop);
}

/// <summary>Keeps the session where only this Windows user can read it.</summary>
public interface IVault
{
    byte[]? Load();
    void Save(byte[]? secret);
}

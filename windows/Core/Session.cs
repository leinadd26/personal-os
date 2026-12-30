namespace PersonalOS.Companion.Core;

/// <summary>A started workspace, until it is ended. A switch keeps the session and its original desktop.</summary>
/// <param name="Original">The desktop before the first start. "Desktop wiederherstellen" leads back here.</param>
/// <param name="Before">The desktop before the latest start, for taking back just that one.</param>
/// <param name="PreviousWorkspaceId">What was active before the latest start.</param>
/// <param name="Placed">The windows that belong to the active workspace.</param>
/// <param name="Arranged">Those windows as the latest start really left them. Null until it is through.</param>
public sealed record Session(
    Guid Id, Guid WorkspaceId, int WorkspaceRevision, DateTimeOffset StartedAt,
    DesktopSnapshot Original, DesktopSnapshot Before, Guid? PreviousWorkspaceId, IReadOnlyList<WindowKey> Placed,
    DesktopSnapshot? Arranged = null);

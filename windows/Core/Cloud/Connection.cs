namespace PersonalOS.Companion.Core.Cloud;

public enum ConnectionStatus
{
    /// <summary>No account. Everything works on this PC alone.</summary>
    SignedOut,
    /// <summary>Signed in, but nobody has allowed the control yet.</summary>
    NeedsPermission,
    Connecting,
    Connected,
    Offline,
    /// <summary>The session has ended by itself.</summary>
    Expired,
    /// <summary>The database has not been extended yet.</summary>
    NotPrepared,
}

public enum SharingKind
{
    /// <summary>Stays on this PC.</summary>
    Private,
    Waiting,
    /// <summary>The library has something of the same name. Only the user can say whether it is the same.</summary>
    Question,
    Shared,
    /// <summary>Shared, but archived in the library, so nobody can start it from outside.</summary>
    Archived,
}

/// <param name="Target">What the question is about.</param>
public sealed record Sharing(Workspace Workspace, SharingKind Kind, LibraryEntry? Target = null);

/// <summary>
/// Connects the companion with the account, and only with permission given at this PC. Tells the server what is true
/// here and carries out what the iPhone asks for, through the same checks as a click in the panel.
/// </summary>
public sealed class Connection : IAsyncDisposable
{
    private static readonly TimeSpan BeatPause = TimeSpan.FromSeconds(15), AskPause = TimeSpan.FromSeconds(3), Acceptance = TimeSpan.FromSeconds(10);
    private const string ThisPcSuffix = " (PC)";

    /// <summary>
    /// The examples every iPad starts with. Untouched ones never travelled, so the server doesn't know them, but
    /// templates and plans may already point to them.
    /// </summary>
    internal static readonly IReadOnlyList<LibraryEntry> Samples =
    [
        new("personal-os", "Personal OS", "square.stack.3d.up"), new("study", "Studium", "books.vertical"),
        new("health", "Gesundheit", "heart"), new("home", "Zuhause", "house"),
    ];

    private readonly CompanionService service;
    private readonly ICloud cloud;
    private readonly Store store;
    private readonly string name;
    private readonly TimeProvider time;
    private readonly Lock gate = new();
    private readonly SemaphoreSlim signal = new(0, 1), acting = new(1, 1), stepping = new(1, 1);
    private readonly CancellationTokenSource ending = new();

    private ConnectionFile file;
    private ConnectionStatus status;
    private bool isRegistered, isLibraryDue, isListening, isAsleep;
    private int misses, executing;
    private long number;
    private PcStatus? told;
    private long toldAt;
    private IReadOnlyList<LibraryEntry>? library;
    private Dictionary<string, int> previews = [];
    private List<(Guid Request, RemoteResult Result)> unsent = [];
    private CancellationTokenSource? listening;
    private Task running = Task.CompletedTask, listener = Task.CompletedTask;

    public Connection(CompanionService service, ICloud cloud, Store store, string name, TimeProvider? time = null)
    {
        (this.service, this.cloud, this.store, this.time) = (service, cloud, store, time ?? TimeProvider.System);
        this.name = name.Trim() is { Length: > 0 } given ? given[..Math.Min(60, given.Length)] : "PC";
        file = store.LoadConnection() ?? new(Guid.NewGuid(), null, false, new Dictionary<Guid, AccountLinks>());
        status = file.IsLeaving || cloud.Account is null ? file is { Allowed: not null, IsLeaving: false } ? ConnectionStatus.Expired : ConnectionStatus.SignedOut
            : IsAllowed ? ConnectionStatus.Connecting : ConnectionStatus.NeedsPermission;
        service.Changed += Wake;
    }

    /// <summary>On whatever thread it happened.</summary>
    public event Action? Changed;

    /// <summary>Something that should not happen. The connection goes on.</summary>
    public event Action<Exception>? Failed;

    public ConnectionStatus Status => status;
    public string PcName => name;
    public string? Email => file.IsLeaving ? null : cloud.Account?.Email;
    /// <summary>A command from outside is being carried out.</summary>
    public bool IsExecuting => Volatile.Read(ref executing) > 0;

    private bool IsAllowed => !file.IsLeaving && cloud.Account is { } account && file.Allowed == account.Id;
    private AccountLinks Links => cloud.Account is { } account && file.Accounts.TryGetValue(account.Id, out var links) ? links : AccountLinks.None;

    /// <summary>What happens to each workspace, by name.</summary>
    public IReadOnlyList<Sharing> Sharings
    {
        get
        {
            lock (gate)
            {
                var links = Links;
                return [.. service.Workspaces.Select(workspace =>
                {
                    if (links.Private.Contains(workspace.Id)) return new Sharing(workspace, SharingKind.Private);
                    if (links.Library.TryGetValue(workspace.Id, out var id))
                    {
                        if (library?.FirstOrDefault(e => e.Id == id)?.IsArchived == true) return new(workspace, SharingKind.Archived);
                        return new(workspace, previews.GetValueOrDefault(id) == workspace.Revision ? SharingKind.Shared : SharingKind.Waiting);
                    }
                    return Collision(workspace, links) is { } target ? new(workspace, SharingKind.Question, target) : new(workspace, SharingKind.Waiting);
                })];
            }
        }
    }

    // MARK: What the user decides

    public void Start() => running = Task.Run(Run);

    /// <summary>Signs in. Nothing is shared and nothing can be controlled before <see cref="Allow"/>.</summary>
    public async Task SignIn(string email, string password)
    {
        await stepping.WaitAsync();
        try
        {
            await cloud.SignIn(email.Trim(), password);
            Forget();
            // A sign-out that never reached the server is overtaken by this.
            Keep(file with { IsLeaving = false });
            // The same account after its session has ended: the permission given here still stands.
            SetStatus(IsAllowed ? ConnectionStatus.Connecting : ConnectionStatus.NeedsPermission);
            if (IsAllowed) return;
            try { await ReadLibrary(default); }
            // Signed in all the same. The library is read again once it can be reached.
            catch (CloudException) { }
        }
        finally
        {
            stepping.Release();
            Wake();
        }
    }

    /// <param name="shared">The workspaces that may be seen and started from outside. Others stay on this PC.</param>
    public void Allow(IReadOnlySet<Guid> shared)
    {
        lock (gate)
        {
            if (cloud.Account is not { } account) return;
            var links = Links with { Private = [.. service.Workspaces.Select(w => w.Id).Where(id => !shared.Contains(id))] };
            Keep(With(account.Id, links) with { Allowed = account.Id });
            isRegistered = false;
        }
        SetStatus(ConnectionStatus.Connecting);
        Wake();
    }

    /// <summary>Takes the permission back at once. The server hears of it as soon as it can be reached.</summary>
    public void Disconnect()
    {
        lock (gate) Keep(file with { Allowed = null, IsLeaving = cloud.Account is not null });
        Forget();
        SetStatus(ConnectionStatus.SignedOut);
        Wake();
    }

    public void SetShared(Guid workspace, bool isShared)
    {
        lock (gate)
        {
            if (cloud.Account is not { } account) return;
            var others = Links.Private.Where(id => id != workspace);
            Keep(With(account.Id, Links with { Private = [.. isShared ? others : others.Append(workspace)] }));
        }
        Changed?.Invoke();
        Wake();
    }

    /// <summary>Answers the question about a workspace of the same name.</summary>
    /// <param name="isSame">Link it with the entry in the library, otherwise add another one.</param>
    public void Decide(Guid workspace, LibraryEntry target, bool isSame)
    {
        if (cloud.Account is not { } account || service.Find(workspace) is not { } local) return;
        // Two of the same name could not be told apart on the iPhone.
        if (!isSame) service.Rename(workspace, FreeName(local.Name), isOwn: true);
        lock (gate) Keep(With(account.Id, Link(workspace, isSame ? target.Id : local.Id.ToString("D"))));
        Changed?.Invoke();
        Wake();
    }

    /// <summary>Something may be different: the desktop, the lock screen, the network.</summary>
    public void Wake()
    {
        try { signal.Release(); }
        catch (SemaphoreFullException) { }
    }

    /// <summary>The PC sleeps, or Personal OS is closed. Says so if there is still time.</summary>
    public async Task Sleep(TimeSpan patience)
    {
        isAsleep = true;
        listening?.Cancel();
        if (!isRegistered || !IsAllowed) return;
        using var stop = new CancellationTokenSource(patience);
        try { await cloud.Report(file.Device, Interlocked.Increment(ref number), new(PcState.Offline), stop.Token).WaitAsync(stop.Token); }
        catch (Exception error) when (error is CloudException or OperationCanceledException) { }
    }

    public void WakeUp()
    {
        isAsleep = false;
        told = null;
        misses = 0;
        isLibraryDue = true;
        Wake();
    }

    // MARK: Links

    private AccountLinks Link(Guid workspace, string id) => Links with { Library = new Dictionary<Guid, string>(Links.Library) { [workspace] = id } };

    private ConnectionFile With(Guid account, AccountLinks links) => file with { Accounts = new Dictionary<Guid, AccountLinks>(file.Accounts) { [account] = links } };

    private void Keep(ConnectionFile changed)
    {
        store.SaveConnection(changed);
        file = changed;
    }

    /// <summary>Everything the library may hold, including examples it has not sent yet.</summary>
    private IEnumerable<LibraryEntry> Known() => (library ?? []).Concat(Samples.Where(s => library?.Any(e => e.Id == s.Id) != true));

    private LibraryEntry? Collision(Workspace workspace, AccountLinks links)
    {
        var id = workspace.Id.ToString("D");
        if (library is null || library.Any(e => e.Id == id)) return null;
        return Known().Where(e => Workspace.SameName(e.Name, workspace.Name) && !links.Library.Values.Contains(e.Id)).OrderBy(e => e.IsArchived).FirstOrDefault();
    }

    private string FreeName(string wanted)
    {
        bool IsTaken(string candidate) => Known().Any(e => Workspace.SameName(e.Name, candidate)) || service.Workspaces.Any(w => Workspace.SameName(w.Name, candidate));
        var free = wanted + ThisPcSuffix;
        for (var next = 2; IsTaken(free); next++) free = $"{wanted} (PC {next})";
        return free;
    }

    // MARK: Staying in step

    private async Task Run()
    {
        while (!ending.IsCancellationRequested)
        {
            var pause = Timeout.InfiniteTimeSpan;
            try
            {
                pause = await Step(ending.Token);
                await signal.WaitAsync(pause, ending.Token);
            }
            catch (OperationCanceledException) { }
            // For example a full disk. Without this, the PC would silently stay offline until the next start.
            catch (Exception error) when (error is not OutOfMemoryException)
            {
                Failed?.Invoke(error);
                try { await Task.Delay(TimeSpan.FromSeconds(10), ending.Token); }
                catch (OperationCanceledException) { }
            }
        }
    }

    /// <summary>One pass: says what is true here, then brings library and previews up to date.</summary>
    /// <returns>How long to wait for the next one, if nothing happens before.</returns>
    internal async Task<TimeSpan> Step(CancellationToken stop = default)
    {
        await stepping.WaitAsync(stop);
        try
        {
            if (isAsleep) return Timeout.InfiniteTimeSpan;
            if (file.IsLeaving) return await Leave(stop);
            if (!IsAllowed) return Timeout.InfiniteTimeSpan;
            if (!isRegistered)
            {
                var known = await cloud.Connect(file.Device, name, stop);
                lock (gate) previews = new(known);
                Interlocked.Exchange(ref number, 0);
                told = null;
                isRegistered = isLibraryDue = true;
            }
            KeepListening();
            await SendResults(stop);
            await Tell(stop);
            if (isLibraryDue)
            {
                isLibraryDue = false;
                try { await ReadLibrary(stop); }
                catch { isLibraryDue = true; throw; }
            }
            await Reconcile(stop);
            await SharePreviews(stop);
            // Taken back while the answer was on its way.
            if (!IsAllowed) return TimeSpan.Zero;
            misses = 0;
            SetStatus(ConnectionStatus.Connected);
            return isListening ? BeatPause : AskPause;
        }
        catch (CloudException error) { return Handle(error); }
        finally { stepping.Release(); }
    }

    private TimeSpan Handle(CloudException error)
    {
        if (!IsAllowed && error.Failure != CloudFailure.SignedOut) return TimeSpan.Zero;
        misses++;
        var pause = TimeSpan.FromSeconds(Math.Min(30, 2 * misses));
        switch (error.Failure)
        {
            case CloudFailure.SignedOut:
                Forget();
                SetStatus(ConnectionStatus.Expired);
                return Timeout.InfiniteTimeSpan;
            case CloudFailure.NotPrepared:
                isRegistered = false;
                SetStatus(ConnectionStatus.NotPrepared);
                return TimeSpan.FromMinutes(1);
            case CloudFailure.Denied:
                // Registered anew once. If that is refused too, the account has no access.
                isRegistered = false;
                if (misses > 1) SetStatus(ConnectionStatus.Offline);
                return pause;
            default:
                SetStatus(ConnectionStatus.Offline);
                return pause;
        }
    }

    private async Task<TimeSpan> Leave(CancellationToken stop)
    {
        try
        {
            if (cloud.Account is not null) await cloud.Disconnect(file.Device, stop);
        }
        catch (CloudException error) when (error.Failure == CloudFailure.Offline)
        {
            misses++;
            return TimeSpan.FromSeconds(Math.Min(60, 3 * misses));
        }
        // Whoever has no session or no access any more can't be reached through it either.
        catch (CloudException) { }
        await cloud.SignOut(stop);
        lock (gate) Keep(file with { IsLeaving = false });
        misses = 0;
        SetStatus(ConnectionStatus.SignedOut);
        return Timeout.InfiniteTimeSpan;
    }

    private void Forget()
    {
        listening?.Cancel();
        lock (gate)
        {
            (isRegistered, isListening, told, library, misses) = (false, false, null, null, 0);
            previews = [];
            unsent = [];
        }
    }

    private void SetStatus(ConnectionStatus next)
    {
        if (status == next) return;
        status = next;
        Changed?.Invoke();
    }

    private async Task ReadLibrary(CancellationToken stop)
    {
        var read = await cloud.ReadLibrary(stop);
        lock (gate) library = read;
        Changed?.Invoke();
    }

    /// <summary>Every shared workspace gets its one entry in the library. Never by name alone.</summary>
    private async Task Reconcile(CancellationToken stop)
    {
        foreach (var workspace in service.Workspaces)
        {
            LibraryEntry? missing = null, linked = null;
            lock (gate)
            {
                if (cloud.Account is not { } account || library is null) return;
                var links = Links;
                if (links.Private.Contains(workspace.Id)) continue;
                if (!links.Library.TryGetValue(workspace.Id, out var id))
                {
                    if (Collision(workspace, links) is not null) continue;
                    id = workspace.Id.ToString("D");
                    Keep(With(account.Id, Link(workspace.Id, id)));
                }
                linked = library.FirstOrDefault(e => e.Id == id);
                if (linked is null) missing = Samples.FirstOrDefault(s => s.Id == id) ?? new(id, workspace.Name);
            }
            if (missing is not null)
            {
                var isNew = await cloud.AddToLibrary(missing, stop);
                lock (gate) library = [.. library ?? [], missing];
                // Somebody was faster, so what is there counts.
                if (!isNew) await ReadLibrary(stop);
                linked = library?.FirstOrDefault(e => e.Id == missing.Id);
            }
            if (linked is null) continue;
            if (service.Find(workspace.Id) is not { IsRenamed: true } renamed)
            {
                // Otherwise the library has the say about names.
                service.Rename(workspace.Id, linked.Name);
                continue;
            }
            if (linked.Name != renamed.Name)
            {
                if (!await cloud.RenameInLibrary(linked.Id, renamed.Name, stop)) continue;
                lock (gate) library = [.. (library ?? []).Select(e => e.Id == linked.Id ? e with { Name = renamed.Name } : e)];
            }
            service.ConfirmName(workspace.Id, renamed.Name);
        }
    }

    private async Task SharePreviews(CancellationToken stop)
    {
        var links = Links;
        var wanted = service.Workspaces.Where(w => !links.Private.Contains(w.Id) && links.Library.ContainsKey(w.Id)).ToDictionary(w => links.Library[w.Id]);
        foreach (var id in previews.Keys.Except(wanted.Keys).ToList())
        {
            await cloud.Unshare(file.Device, id, stop);
            lock (gate) previews.Remove(id);
            Changed?.Invoke();
        }
        foreach (var (id, workspace) in wanted)
        {
            if (previews.GetValueOrDefault(id) == workspace.Revision) continue;
            await cloud.Share(file.Device, id, workspace.Revision, LayoutPreview.Of(workspace.Monitors, workspace.Windows), stop);
            lock (gate) previews[id] = workspace.Revision;
            Changed?.Invoke();
        }
    }

    // MARK: What is true here

    private PcStatus Look()
    {
        var links = Links;
        var state = service.IsUsable ? PcState.Ready : PcState.Locked;
        if (service.Session is not { } session) return new(state);
        var shared = links.Private.Contains(session.WorkspaceId) ? null : links.Library.GetValueOrDefault(session.WorkspaceId);
        return new(state, shared, session.Id, service.ReviewSession().Count > 0, service.CanRestore);
    }

    /// <summary>At once if something has changed, otherwise only as a sign of life.</summary>
    private async Task Tell(CancellationToken stop)
    {
        // While windows move, nothing is settled yet. The result says it afterwards.
        if (IsExecuting) return;
        var next = Interlocked.Increment(ref number);
        var now = Look();
        // Without a line to the server, every pass asks whether something is waiting.
        if (now == told && isListening && time.GetElapsedTime(toldAt) < BeatPause - TimeSpan.FromSeconds(1)) return;
        var isWaiting = await cloud.Report(file.Device, next, now, stop);
        (told, toldAt) = (now, time.GetTimestamp());
        if (isWaiting) _ = TakeCommand();
    }

    // MARK: Listening

    private void KeepListening()
    {
        if (!listener.IsCompleted) return;
        listening = CancellationTokenSource.CreateLinkedTokenSource(ending.Token);
        listener = Hear(listening.Token);
    }

    private async Task Hear(CancellationToken stop)
    {
        // Longer after every attempt that led nowhere. Meanwhile the passes ask by themselves.
        for (var attempt = 0; !stop.IsCancellationRequested; attempt++)
        {
            var hasListened = false;
            try
            {
                await cloud.Listen(file.Device, happened =>
                {
                    if (stop.IsCancellationRequested) return;
                    switch (happened)
                    {
                        case CloudEvent.Listening:
                            isListening = hasListened = true;
                            told = null;
                            isLibraryDue = true;
                            Wake();
                            break;
                        case CloudEvent.Command:
                            _ = TakeCommand();
                            break;
                        case CloudEvent.Library:
                            isLibraryDue = true;
                            Wake();
                            break;
                    }
                }, stop);
            }
            catch (Exception error) when (error is OperationCanceledException or CloudException) { }
            if (stop.IsCancellationRequested) return;
            isListening = false;
            if (hasListened) attempt = 0;
            Wake();
            try { await Task.Delay(TimeSpan.FromSeconds(Math.Min(60, 1 << Math.Min(attempt, 6))), time, stop); }
            catch (OperationCanceledException) { return; }
        }
    }

    // MARK: Commands

    /// <summary>
    /// Takes over what is waiting, at most once. The server hands every command out a single time, and one that
    /// took too long to arrive is not carried out any more.
    /// </summary>
    internal async Task TakeCommand()
    {
        await acting.WaitAsync();
        Interlocked.Increment(ref executing);
        try
        {
            if (!IsAllowed || !isRegistered || isAsleep) return;
            var asked = time.GetTimestamp();
            if (await cloud.Claim(file.Device, ending.Token) is not { } command) return;
            var result = !IsAllowed ? new(RemoteStatus.Refused, RemoteReason.NotShared)
                : isAsleep || time.GetElapsedTime(asked) >= Acceptance ? new(RemoteStatus.Refused, RemoteReason.TooLate)
                : await CarryOut(command);
            lock (gate) unsent.Add((command.Request, result));
            await SendResults(ending.Token);
        }
        catch (CloudException error) when (error.Failure == CloudFailure.Denied) { isRegistered = false; }
        // The result stays in the list. Nothing is ever asked for or carried out a second time.
        catch (Exception error) when (error is CloudException or OperationCanceledException) { }
        finally
        {
            Interlocked.Decrement(ref executing);
            acting.Release();
            Wake();
        }
    }

    /// <summary>Once nothing is being carried out any more.</summary>
    internal async Task TakeCommandSettled()
    {
        await acting.WaitAsync();
        acting.Release();
    }

    private async Task<RemoteResult> CarryOut(RemoteCommand command)
    {
        try
        {
            Command local;
            if (command.Action is RemoteAction.EndRestore or RemoteAction.EndKeep)
            {
                if (command.Session is null) return new(RemoteStatus.Refused, RemoteReason.Outdated);
                local = new EndCommand(command.Session, command.Action == RemoteAction.EndRestore);
            }
            else
            {
                var links = Links;
                var id = links.Library.FirstOrDefault(l => l.Value == command.Workspace).Key;
                if (links.Private.Contains(id) || service.Find(id) is not { } workspace) return new(RemoteStatus.Refused, RemoteReason.NotShared);
                if (command.Action == RemoteAction.Start != command.Session is null || command.Revision is not { } revision) return new(RemoteStatus.Refused, RemoteReason.Outdated);
                // Whatever is missing is reported. Questions that need a look at the desk stay at the PC.
                local = new StartCommand(workspace.Id, revision, command.Session, AllowMissing: true);
            }
            return Describe(await service.Execute(local));
        }
        catch (Exception error) when (error is not OutOfMemoryException)
        {
            Failed?.Invoke(error);
            return new(RemoteStatus.Failed, RemoteReason.Error);
        }
    }

    private static RemoteResult Describe(Outcome outcome) => outcome.Kind switch
    {
        OutcomeKind.Done => new(RemoteStatus.Done, null, outcome.Arranged, outcome.Total),
        OutcomeKind.Partial => new(RemoteStatus.Partial, null, outcome.Arranged, outcome.Total),
        OutcomeKind.Failed => new(RemoteStatus.Failed, null, outcome.Arranged, outcome.Total),
        var refused => new(RemoteStatus.Refused, refused switch
        {
            OutcomeKind.Busy => RemoteReason.Busy, OutcomeKind.Locked => RemoteReason.Locked, OutcomeKind.NeedsChoice => RemoteReason.Choice,
            OutcomeKind.WindowMissing => RemoteReason.MissingWindows, OutcomeKind.MonitorMissing => RemoteReason.MissingMonitor,
            OutcomeKind.NothingToRestore => RemoteReason.NothingToRestore, _ => RemoteReason.Outdated,
        }, outcome.Arranged, outcome.Total),
    };

    /// <summary>What came of the commands, together with what is true now.</summary>
    private async Task SendResults(CancellationToken stop)
    {
        while (true)
        {
            (Guid Request, RemoteResult Result) next;
            lock (gate)
            {
                if (unsent.Count == 0) return;
                next = unsent[0];
            }
            var report = Interlocked.Increment(ref number);
            var now = Look();
            await cloud.Finish(file.Device, next.Request, next.Result, report, now, stop);
            (told, toldAt) = (now, time.GetTimestamp());
            lock (gate) unsent.Remove(next);
        }
    }

    public async ValueTask DisposeAsync()
    {
        service.Changed -= Wake;
        await ending.CancelAsync();
        // A command that has begun is carried through.
        await acting.WaitAsync();
        await running;
        await listener;
        acting.Release();
    }
}

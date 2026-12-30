using PersonalOS.Companion.Core.Cloud;

namespace PersonalOS.Companion.Tests;

/// <summary>A server in memory with the rules of the database functions, and everything that can go wrong on the way.</summary>
public sealed class FakeCloud : ICloud
{
    public sealed class Sent(RemoteCommand command)
    {
        public RemoteCommand Command => command;
        public string Status { get; set; } = "open";
        public RemoteResult? Result { get; set; }
    }

    public static readonly CloudAccount Daniel = new(Guid.Parse("00000000-0000-4000-8000-000000000001"), "test@example.com");

    private readonly Lock gate = new();
    private Action<CloudEvent>? listener;
    private TaskCompletionSource? line;

    public CloudAccount? Account { get; set; }
    public CloudAccount Next { get; set; } = Daniel;
    public CloudFailure? Failure { get; set; }
    /// <summary>What was asked arrives, only the answer gets lost.</summary>
    public string? LostAnswer { get; set; }
    /// <summary>Holds a call until it is released.</summary>
    public Dictionary<string, Task> Held { get; } = [];
    public bool CanListen { get; set; } = true;

    public List<string> Log { get; } = [];
    public Guid? Device { get; private set; }
    public PcStatus? Status { get; private set; }
    public Dictionary<string, (int Revision, LayoutPreview Layout)> Previews { get; } = [];
    public List<LibraryEntry> Library { get; } = [];
    public List<Sent> Commands { get; } = [];
    private long latest;

    public Sent Ask(RemoteAction action, string? workspace, Guid? session, int revision = 1)
    {
        var sent = new Sent(new(Guid.NewGuid(), action, workspace, workspace is null ? null : revision, session));
        lock (gate) Commands.Add(sent);
        listener?.Invoke(CloudEvent.Command);
        return sent;
    }

    public void Change(LibraryEntry entry)
    {
        Library.RemoveAll(e => e.Id == entry.Id);
        Library.Add(entry);
        listener?.Invoke(CloudEvent.Library);
    }

    public void Break() => line?.TrySetResult();

    private async Task<T> Do<T>(string what, Func<T> action)
    {
        if (Held.TryGetValue(what, out var held)) await held;
        lock (gate)
        {
            if (Failure is { } failure)
            {
                if (failure == CloudFailure.SignedOut) Account = null;
                throw new CloudException(failure);
            }
            Log.Add(what);
            var result = action();
            if (LostAnswer != what) return result;
            LostAnswer = null;
            throw new CloudException(CloudFailure.Offline);
        }
    }

    private Task Do(string what, Action action) => Do(what, () => { action(); return 0; });

    private void Require(Guid device)
    {
        if (Device != device || Account is null) throw new CloudException(CloudFailure.Denied);
    }

    public Task<CloudAccount> SignIn(string email, string password, CancellationToken stop) => Do("signin", () =>
        password == "richtig" ? Account = Next : throw new CloudException(CloudFailure.WrongCredentials));

    public Task SignOut(CancellationToken stop)
    {
        Log.Add("signout");
        Account = null;
        return Task.CompletedTask;
    }

    public Task<IReadOnlyDictionary<string, int>> Connect(Guid device, string name, CancellationToken stop) => Do<IReadOnlyDictionary<string, int>>("connect", () =>
    {
        (Device, Status, latest) = (device, new(PcState.Offline), 0);
        foreach (var command in Commands.Where(c => c.Status is "open" or "claimed")) command.Status = command.Status == "open" ? "cancelled" : "unclear";
        return Previews.ToDictionary(p => p.Key, p => p.Value.Revision);
    });

    public Task Disconnect(Guid device, CancellationToken stop) => Do("disconnect", () =>
    {
        (Device, Status) = (null, null);
        Previews.Clear();
        foreach (var command in Commands.Where(c => c.Status == "open")) command.Status = "cancelled";
    });

    public Task<bool> Report(Guid device, long number, PcStatus status, CancellationToken stop) => Do("report", () =>
    {
        Require(device);
        if (number > latest) (latest, Status) = (number, status);
        return Commands.Any(c => c.Status == "open");
    });

    public Task<RemoteCommand?> Claim(Guid device, CancellationToken stop) => Do("claim", () =>
    {
        Require(device);
        if (Commands.FirstOrDefault(c => c.Status == "open") is not { } open) return null;
        open.Status = "claimed";
        return open.Command;
    });

    public Task Finish(Guid device, Guid request, RemoteResult result, long number, PcStatus status, CancellationToken stop) => Do("finish", () =>
    {
        Require(device);
        if (number > latest) (latest, Status) = (number, status);
        var command = Commands.First(c => c.Command.Request == request);
        if (command.Status is "claimed" or "unclear") (command.Status, command.Result) = ("finished", result);
    });

    public Task Share(Guid device, string workspace, int revision, LayoutPreview layout, CancellationToken stop) => Do("share", () => { Require(device); Previews[workspace] = (revision, layout); });
    public Task Unshare(Guid device, string workspace, CancellationToken stop) => Do("unshare", () => { Require(device); Previews.Remove(workspace); });
    public Task<IReadOnlyList<LibraryEntry>> ReadLibrary(CancellationToken stop) => Do<IReadOnlyList<LibraryEntry>>("library", () => [.. Library]);

    public Task<bool> AddToLibrary(LibraryEntry entry, CancellationToken stop) => Do("add", () =>
    {
        if (Library.Any(e => e.Id == entry.Id)) return false;
        Library.Add(entry);
        return true;
    });

    public Task<bool> RenameInLibrary(string id, string name, CancellationToken stop) => Do("rename", () =>
    {
        var index = Library.FindIndex(e => e.Id == id);
        if (index >= 0) Library[index] = Library[index] with { Name = name };
        return index >= 0;
    });

    public async Task Listen(Guid device, Action<CloudEvent> onEvent, CancellationToken stop)
    {
        if (!CanListen || Failure is not null) throw new CloudException(CloudFailure.Offline);
        line = new(TaskCreationOptions.RunContinuationsAsynchronously);
        listener = onEvent;
        onEvent(CloudEvent.Listening);
        try { await line.Task.WaitAsync(stop); }
        finally { listener = null; }
    }
}

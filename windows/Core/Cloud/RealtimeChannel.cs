using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace PersonalOS.Companion.Core.Cloud;

/// <summary>One channel of Supabase Realtime, just enough to hear that a row has changed.</summary>
internal sealed class RealtimeChannel(Uri project, string key, Func<CancellationToken, Task<string>> token)
{
    public sealed record Topic(string Event, string Table, string? Filter, CloudEvent Meaning);

    private static readonly TimeSpan Beat = TimeSpan.FromSeconds(20);
    private readonly SemaphoreSlim sending = new(1, 1);
    private int number;

    /// <summary>Until the connection breaks or <paramref name="stop"/>. Whoever wants more starts it again.</summary>
    public async Task Run(string name, IReadOnlyList<Topic> topics, Action<CloudEvent> onEvent, CancellationToken stop)
    {
        using var ending = CancellationTokenSource.CreateLinkedTokenSource(stop);
        using var socket = new ClientWebSocket();
        var topic = $"realtime:{name}";
        var access = await token(stop);
        try
        {
            using (var patience = CancellationTokenSource.CreateLinkedTokenSource(stop))
            {
                patience.CancelAfter(TimeSpan.FromSeconds(8));
                var address = new UriBuilder(new Uri(project, "realtime/v1/websocket")) { Query = $"apikey={Uri.EscapeDataString(key)}&vsn=1.0.0" };
                address.Scheme = project.Scheme == "https" ? "wss" : "ws";
                await socket.ConnectAsync(address.Uri, patience.Token);
            }
            var changes = new JsonArray([.. topics.Select(t =>
            {
                var change = new JsonObject { ["event"] = t.Event, ["schema"] = "public", ["table"] = t.Table };
                if (t.Filter is not null) change["filter"] = t.Filter;
                return (JsonNode)change;
            })]);
            await Send(socket, topic, "phx_join", new()
            {
                ["config"] = new JsonObject
                {
                    ["broadcast"] = new JsonObject { ["ack"] = false, ["self"] = false }, ["presence"] = new JsonObject { ["key"] = "" },
                    ["postgres_changes"] = changes, ["private"] = false,
                },
                ["access_token"] = access,
            }, ending.Token);

            var heard = Environment.TickCount64;
            var beating = KeepAlive();
            try
            {
                while (await Receive(socket, ending.Token) is { } message)
                {
                    Volatile.Write(ref heard, Environment.TickCount64);
                    if ((string?)message["topic"] != topic) continue;
                    var payload = message["payload"];
                    string? status = (string?)payload?["status"], extension = (string?)payload?["extension"];
                    switch ((string?)message["event"])
                    {
                        // Joining alone is not enough: only this says that the database reports its changes.
                        case "system" when extension == "postgres_changes":
                            if (status != "ok") return;
                            onEvent(CloudEvent.Listening);
                            break;
                        case "postgres_changes":
                            var table = (string?)payload?["data"]?["table"];
                            if (topics.FirstOrDefault(t => t.Table == table) is { } known) onEvent(known.Meaning);
                            break;
                        case "phx_reply" when status == "error":
                        case "phx_error" or "phx_close":
                            return;
                    }
                }
            }
            finally
            {
                await ending.CancelAsync();
                await beating;
            }

            async Task KeepAlive()
            {
                try
                {
                    while (true)
                    {
                        await Task.Delay(Beat, ending.Token);
                        // Every beat is answered. Silence means that the line is dead, even if nobody has said so.
                        if (Environment.TickCount64 - Volatile.Read(ref heard) > 2 * Beat.TotalMilliseconds + 5000) break;
                        await Send(socket, "phoenix", "heartbeat", [], ending.Token);
                        var current = await token(ending.Token);
                        if (current != access) await Send(socket, topic, "access_token", new() { ["access_token"] = access = current }, ending.Token);
                    }
                }
                catch (Exception error) when (error is OperationCanceledException or WebSocketException or CloudException or ObjectDisposedException or InvalidOperationException) { }
                socket.Abort();
            }
        }
        catch (Exception error) when (error is WebSocketException or IOException or JsonException or OperationCanceledException or ObjectDisposedException) { }
        stop.ThrowIfCancellationRequested();
    }

    private async Task Send(ClientWebSocket socket, string topic, string name, JsonObject payload, CancellationToken stop)
    {
        var message = new JsonObject { ["topic"] = topic, ["event"] = name, ["payload"] = payload, ["ref"] = Interlocked.Increment(ref number).ToString(), ["join_ref"] = topic == "phoenix" ? null : "1" };
        await sending.WaitAsync(stop);
        try { await socket.SendAsync(Encoding.UTF8.GetBytes(message.ToJsonString()), WebSocketMessageType.Text, true, stop); }
        finally { sending.Release(); }
    }

    private static async Task<JsonNode?> Receive(ClientWebSocket socket, CancellationToken stop)
    {
        using var whole = new MemoryStream();
        var part = new byte[8192];
        while (true)
        {
            var read = await socket.ReceiveAsync(part.AsMemory(), stop);
            if (read.MessageType == WebSocketMessageType.Close) return null;
            whole.Write(part, 0, read.Count);
            if (whole.Length > 4_000_000) return null;
            if (read.EndOfMessage) return JsonNode.Parse(whole.GetBuffer().AsSpan(0, (int)whole.Length));
        }
    }
}

using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace PersonalOS.Companion.Core.Cloud;

/// <summary>
/// The private Personal OS project. The publishable key is meant to be part of an app: without a signed-in owner
/// it opens nothing. The PC only ever calls out, it never listens on the network.
/// </summary>
public sealed class SupabaseCloud : ICloud, IDisposable
{
    public static readonly Uri Project = new("https://ymzybhkgjxiidhibwiig.supabase.co");
    public const string PublishableKey = "sb_publishable__MC5jQKrOv4S_HRHOtTz5A_wMQ9FOaz";

    /// <param name="ExpiresAt">By this PC's clock, counted from the moment the token arrived.</param>
    private sealed record Session(string Access, string Refresh, DateTimeOffset ExpiresAt, Guid User, string Email);

    private readonly Uri project;
    private readonly string key;
    private readonly IVault vault;
    private readonly TimeProvider time;
    private readonly HttpClient http;
    private readonly SemaphoreSlim renewing = new(1, 1);
    private Session? session;

    public SupabaseCloud(IVault vault, Uri? project = null, string key = PublishableKey, HttpMessageHandler? handler = null, TimeProvider? time = null)
    {
        (this.vault, this.project, this.key, this.time) = (vault, project ?? Project, key, time ?? TimeProvider.System);
        http = new(handler ?? new SocketsHttpHandler { PooledConnectionLifetime = TimeSpan.FromMinutes(5), ConnectTimeout = TimeSpan.FromSeconds(5) }) { Timeout = TimeSpan.FromSeconds(8) };
        http.DefaultRequestHeaders.Add("apikey", key);
        try { session = vault.Load() is { } stored ? JsonSerializer.Deserialize<Session>(stored) : null; }
        // Damaged, or from another Windows user. Signing in again helps.
        catch (JsonException) { }
    }

    public CloudAccount? Account => session is { } s ? new(s.User, s.Email) : null;

    // MARK: Account

    public async Task<CloudAccount> SignIn(string email, string password, CancellationToken stop = default)
    {
        var answer = await Send(HttpMethod.Post, "auth/v1/token?grant_type=password", new JsonObject { ["email"] = email, ["password"] = password }, null, stop);
        if (answer.Status is HttpStatusCode.BadRequest or HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.UnprocessableEntity)
            throw new CloudException(CloudFailure.WrongCredentials);
        Keep(Read(answer));
        return Account!;
    }

    public async Task SignOut(CancellationToken stop = default)
    {
        var ended = session;
        Keep(null);
        if (ended is null) return;
        try { await Send(HttpMethod.Post, "auth/v1/logout?scope=local", null, ended.Access, stop); }
        // It is gone here either way.
        catch (CloudException) { }
    }

    private void Keep(Session? changed)
    {
        // First on disk: a renewed token replaces the old one for good.
        vault.Save(changed is null ? null : JsonSerializer.SerializeToUtf8Bytes(changed));
        session = changed;
    }

    private Session Read((HttpStatusCode Status, string Body) answer)
    {
        if (!IsSuccess(answer.Status)) throw Refusal(answer);
        try
        {
            var body = JsonNode.Parse(answer.Body)!;
            return new((string)body["access_token"]!, (string)body["refresh_token"]!, time.GetUtcNow().AddSeconds((double)body["expires_in"]!),
                Guid.Parse((string)body["user"]!["id"]!), (string?)body["user"]!["email"] ?? "");
        }
        catch (Exception error) when (error is JsonException or NullReferenceException or InvalidOperationException or FormatException or ArgumentNullException)
        {
            throw new CloudException(CloudFailure.Rejected, "Unerwartete Antwort der Anmeldung");
        }
    }

    /// <summary>A token that is valid for a while longer.</summary>
    private async Task<string> Token(string? refused, CancellationToken stop)
    {
        await renewing.WaitAsync(stop);
        try
        {
            if (session is not { } current) throw new CloudException(CloudFailure.SignedOut);
            if (current.Access != refused && current.ExpiresAt - time.GetUtcNow() > TimeSpan.FromSeconds(60)) return current.Access;
            // Not cancelled halfway: the answer holds the only token that is valid from then on.
            var answer = await Send(HttpMethod.Post, "auth/v1/token?grant_type=refresh_token", new JsonObject { ["refresh_token"] = current.Refresh }, null, default);
            if (session != current) throw new CloudException(CloudFailure.SignedOut);
            if (answer.Status is HttpStatusCode.BadRequest or HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
            {
                Keep(null);
                throw new CloudException(CloudFailure.SignedOut);
            }
            var renewed = Read(answer);
            Keep(renewed);
            return renewed.Access;
        }
        finally { renewing.Release(); }
    }

    // MARK: The PC

    public async Task<IReadOnlyDictionary<string, int>> Connect(Guid device, string name, CancellationToken stop = default)
    {
        var answer = await Call("pc_connect", new() { ["p_device"] = device, ["p_name"] = name }, stop);
        return answer!["previews"]!.AsObject().ToDictionary(p => p.Key, p => (int)p.Value!);
    }

    public Task Disconnect(Guid device, CancellationToken stop = default) => Call("pc_disconnect", new() { ["p_device"] = device }, stop);

    public async Task<bool> Report(Guid device, long number, PcStatus status, CancellationToken stop = default) =>
        (bool)(await Call("pc_report", Describe(new() { ["p_device"] = device }, number, status), stop))!["isWaiting"]!;

    public async Task<RemoteCommand?> Claim(Guid device, CancellationToken stop = default)
    {
        if (await Call("pc_claim", new() { ["p_device"] = device }, stop) is not { } c) return null;
        RemoteAction action = (string)c["kind"]! switch
        {
            "start" => RemoteAction.Start, "switch" => RemoteAction.Switch, "end_restore" => RemoteAction.EndRestore, "end_keep" => RemoteAction.EndKeep,
            var other => throw new CloudException(CloudFailure.Rejected, $"Unbekannte Aktion {other}"),
        };
        return new((Guid)c["request"]!, action, (string?)c["workspace"], (int?)c["revision"], (Guid?)c["session"]);
    }

    public Task Finish(Guid device, Guid request, RemoteResult result, long number, PcStatus status, CancellationToken stop = default) =>
        Call("pc_finish", Describe(new()
        {
            ["p_device"] = device, ["p_request"] = request, ["p_status"] = result.Status.ToString().ToLowerInvariant(),
            ["p_reason"] = result.Reason is { } reason ? JsonNamingPolicy.SnakeCaseLower.ConvertName(reason.ToString()) : null,
            ["p_arranged"] = result.Arranged, ["p_total"] = result.Total,
        }, number, status), stop);

    private static JsonObject Describe(JsonObject body, long number, PcStatus status)
    {
        body["p_no"] = number;
        body["p_state"] = status.State.ToString().ToLowerInvariant();
        body["p_workspace"] = status.Session is null ? null : status.Workspace;
        body["p_session"] = status.Session;
        body["p_changed"] = status.Session is not null && status.IsChanged;
        body["p_restorable"] = status.Session is not null && status.CanRestore;
        return body;
    }

    public Task Share(Guid device, string workspace, int revision, LayoutPreview layout, CancellationToken stop = default) =>
        Call("pc_share", new() { ["p_device"] = device, ["p_workspace"] = workspace, ["p_revision"] = revision, ["p_layout"] = PreviewFormat.Write(layout) }, stop);

    public Task Unshare(Guid device, string workspace, CancellationToken stop = default) =>
        Call("pc_unshare", new() { ["p_device"] = device, ["p_workspace"] = workspace }, stop);

    // MARK: The library

    public async Task<IReadOnlyList<LibraryEntry>> ReadLibrary(CancellationToken stop = default)
    {
        var rows = await Rest(HttpMethod.Get, "workspaces?select=record_key,payload&is_deleted=eq.false&order=record_key", null, stop);
        List<LibraryEntry> entries = [];
        foreach (var row in rows!.AsArray())
        {
            // An entry in a newer format is still there, it only can't be read.
            var workspace = row!["payload"]?["workspace"];
            var id = (string)row["record_key"]!;
            entries.Add(new(id, (string?)workspace?["name"] ?? "", (string?)workspace?["symbol"] ?? "display", (bool?)row["payload"]?["isArchived"] ?? false));
        }
        return entries;
    }

    public async Task<bool> AddToLibrary(LibraryEntry entry, CancellationToken stop = default)
    {
        // The same format as the iPad's WorkspaceValue, which every version of the app reads.
        var row = new JsonObject
        {
            ["record_key"] = entry.Id, ["revision"] = 1,
            ["payload"] = new JsonObject
            {
                ["version"] = 1, ["position"] = 1000, ["isArchived"] = entry.IsArchived,
                ["workspace"] = new JsonObject { ["id"] = entry.Id, ["name"] = entry.Name, ["symbol"] = entry.Symbol },
            },
        };
        try
        {
            await Rest(HttpMethod.Post, "workspaces", row, stop);
            return true;
        }
        catch (CloudException error) when (error.Message.Contains("23505")) { return false; }
    }

    public async Task<bool> RenameInLibrary(string id, string name, CancellationToken stop = default)
    {
        var row = $"workspaces?record_key=eq.{Uri.EscapeDataString(id)}&is_deleted=eq.false";
        // The answer to a change doesn't say whether a row was hit, so it is read again.
        for (var attempt = 0; attempt < 4; attempt++)
        {
            if ((await Rest(HttpMethod.Get, row + "&select=payload,revision", null, stop))!.AsArray() is not [{ } entry]) return false;
            var payload = entry["payload"]!.DeepClone().AsObject();
            if (payload["workspace"] is not JsonObject workspace || workspace["name"] is not { } current) return false;
            if ((string?)current == name) return true;
            if (attempt == 3) break;
            workspace["name"] = name;
            var revision = (long)entry["revision"]!;
            await Rest(HttpMethod.Patch, $"{row}&revision=eq.{revision}", new() { ["payload"] = payload, ["revision"] = revision + 1 }, stop);
        }
        return false;
    }

    private Task<JsonNode?> Call(string function, JsonObject body, CancellationToken stop) => Rest(HttpMethod.Post, $"rpc/{function}", body, stop);

    private async Task<JsonNode?> Rest(HttpMethod method, string path, JsonObject? body, CancellationToken stop)
    {
        var token = await Token(null, stop);
        var answer = await Send(method, $"rest/v1/{path}", body, token, stop);
        // Refused although it should be valid, for example because this PC's clock was set.
        if (answer.Status == HttpStatusCode.Unauthorized) answer = await Send(method, $"rest/v1/{path}", body, await Token(token, stop), stop);
        if (!IsSuccess(answer.Status)) throw Refusal(answer);
        try { return answer.Body == "" ? null : JsonNode.Parse(answer.Body); }
        catch (JsonException) { throw new CloudException(CloudFailure.Offline, "Keine Antwort des Servers, sondern etwas dazwischen"); }
    }

    // MARK: Sending

    private static bool IsSuccess(HttpStatusCode status) => (int)status is >= 200 and < 300;

    private async Task<(HttpStatusCode Status, string Body)> Send(HttpMethod method, string path, JsonObject? body, string? token, CancellationToken stop)
    {
        using var request = new HttpRequestMessage(method, new Uri(project, path));
        if (body is not null) request.Content = JsonContent.Create(body);
        if (token is not null) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        try
        {
            using var answer = await http.SendAsync(request, stop);
            return (answer.StatusCode, await answer.Content.ReadAsStringAsync(stop));
        }
        catch (Exception error) when (error is HttpRequestException or IOException || error is OperationCanceledException && !stop.IsCancellationRequested)
        {
            throw new CloudException(CloudFailure.Offline);
        }
    }

    private static CloudException Refusal((HttpStatusCode Status, string Body) answer)
    {
        string code = "", message = "";
        try
        {
            if (JsonNode.Parse(answer.Body) is JsonObject body)
                (code, message) = (body["code"]?.ToString() ?? "", body["message"]?.ToString() ?? body["msg"]?.ToString() ?? "");
        }
        catch (JsonException) { }
        return new(code switch
        {
            "42501" => CloudFailure.Denied,
            // Table or function is not there yet.
            "PGRST202" or "PGRST205" or "42P01" or "42883" => CloudFailure.NotPrepared,
            _ when (int)answer.Status >= 500 || answer.Status is HttpStatusCode.TooManyRequests or HttpStatusCode.RequestTimeout => CloudFailure.Offline,
            _ => CloudFailure.Rejected,
        }, $"{(int)answer.Status} {code} {message}");
    }

    // MARK: Realtime

    public Task Listen(Guid device, Action<CloudEvent> onEvent, CancellationToken stop) =>
        new RealtimeChannel(project, key, token => Token(null, token)).Run($"pc-{device:D}",
        [
            new("INSERT", "pc_commands", $"device_id=eq.{device:D}", CloudEvent.Command),
            new("*", "workspaces", null, CloudEvent.Library),
        ], onEvent, stop);

    public void Dispose() => http.Dispose();
}

using System.Net;
using System.Net.Http.Json;
using System.Text.Json.Nodes;
using PersonalOS.Companion.Core.Cloud;

[assembly: CollectionBehavior(DisableTestParallelization = true)]

namespace PersonalOS.Companion.Tests;

/// <summary>
/// The real client and the real database functions, sign-in, rights and realtime of a local Supabase. The iPhone is
/// played by plain requests with a sign-in of its own.
/// </summary>
public sealed class CloudTests : IAsyncLifetime
{
    private static readonly Uri Url = new(Environment.GetEnvironmentVariable("SUPABASE_URL") ?? throw new InvalidOperationException("SUPABASE_URL fehlt"));
    private static readonly string Key = Environment.GetEnvironmentVariable("SUPABASE_KEY")!, Password = Environment.GetEnvironmentVariable("TEST_PASSWORD")!;
    private const string Owner = "owner@example.test", Stranger = "stranger@example.test";

    private sealed class Memory : IVault
    {
        public byte[]? Secret;
        public byte[]? Load() => Secret;
        public void Save(byte[]? secret) => Secret = secret;
    }

    private readonly string name = "PC " + Guid.NewGuid().ToString("N")[..8];
    private readonly TemporaryFolder folder = new();
    private readonly FakeDesktop desktop = FakeDesktop.WithTwoMonitors();
    private readonly Memory vault = new();
    private readonly WindowKey chrome, code;
    private readonly HttpClient http = new() { BaseAddress = Url };
    private CompanionService service;
    private SupabaseCloud cloud;
    private Connection connection;
    private string phone = "";

    public CloudTests()
    {
        Assert.True(Url.IsLoopback, "Nur lokal");
        chrome = desktop.Open("Chrome", "Kurs", new(0, 0, 1920, 1152));
        code = desktop.Open("Code", "Projekt", new(-1920, 0, 1920, 1200));
        service = new(desktop, folder.Store);
        cloud = new(vault, Url, Key);
        connection = new(service, cloud, folder.Store, name);
        http.DefaultRequestHeaders.Add("apikey", Key);
    }

    public async Task InitializeAsync() => phone = await Login(Owner);

    public async Task DisposeAsync()
    {
        connection.Disconnect();
        await connection.Step();
        await connection.DisposeAsync();
        folder.Dispose();
    }

    private async Task<string> Login(string email)
    {
        var answer = await http.PostAsJsonAsync("auth/v1/token?grant_type=password", new { email, password = Password });
        answer.EnsureSuccessStatusCode();
        return (string)(await answer.Content.ReadFromJsonAsync<JsonNode>())!["access_token"]!;
    }

    private async Task<(HttpStatusCode Status, JsonNode? Body)> Rest(string path, object? body = null, string? token = null, HttpMethod? method = null)
    {
        using var request = new HttpRequestMessage(method ?? (body is null ? HttpMethod.Get : HttpMethod.Post), "rest/v1/" + path);
        if (body is not null) request.Content = JsonContent.Create(body);
        request.Headers.Authorization = new("Bearer", token ?? phone);
        using var answer = await http.SendAsync(request);
        var text = await answer.Content.ReadAsStringAsync();
        return (answer.StatusCode, text == "" ? null : JsonNode.Parse(text));
    }

    private async Task<JsonNode> Overview() => (await Rest("rpc/pc_overview", new { })).Body!;
    private async Task<JsonNode?> Pc() => (await Overview())["pcs"]!.AsArray().FirstOrDefault(p => (string)p!["name"]! == name);

    private async Task<JsonNode> Send(string kind, string? workspace, Guid? request = null)
    {
        var overview = await Overview();
        var pc = overview["pcs"]!.AsArray().First(p => (string)p!["name"]! == name)!;
        var revision = workspace is null ? null : pc["previews"]!.AsArray().First(p => (string)p!["workspace"]! == workspace)!["revision"]!.DeepClone();
        var (status, body) = await Rest("rpc/pc_send", new JsonObject
        {
            ["p_request"] = request ?? Guid.NewGuid(), ["p_device"] = pc["id"]!.DeepClone(), ["p_kind"] = kind, ["p_workspace"] = workspace, ["p_revision"] = revision,
            ["p_session"] = pc["session"]?.DeepClone(), ["p_asked_at"] = overview["now"]!.DeepClone(),
        });
        Assert.True(status == HttpStatusCode.OK, $"{status} {body}");
        return body!;
    }

    private async Task<JsonNode> Finished(JsonNode sent)
    {
        JsonNode? now = null;
        await Until(async () => (string)(now = (await Rest("rpc/pc_command", new { p_request = (string)sent["request"]! })).Body)!["status"]! is not ("open" or "claimed"));
        return now!;
    }

    private static async Task Until(Func<Task<bool>> isTrue, int seconds = 12)
    {
        var end = Environment.TickCount64 + seconds * 1000;
        while (!await isTrue())
        {
            Assert.True(Environment.TickCount64 < end, "Zu lange gewartet");
            await Task.Delay(50);
        }
    }

    private Workspace Save(string name) => service.Save(name, desktop.Monitors, Arrangement.Capture(desktop.Read()))!;

    private async Task Connect(bool withLoop = true)
    {
        await connection.SignIn(Owner, Password);
        connection.Allow(service.Workspaces.Select(w => w.Id).ToHashSet());
        if (withLoop) connection.Start();
        else for (var i = 0; i < 2; i++) await connection.Step();
        await Until(() => Task.FromResult(connection.Status == ConnectionStatus.Connected && connection.Sharings.All(s => s.Kind == SharingKind.Shared)));
    }

    [Fact]
    public async Task FromSigningInToTheRestoredDesktop()
    {
        var a = Save("Programmieren " + Guid.NewGuid().ToString("N")[..6]);
        desktop.Drag(chrome, new(100, 100, 800, 600));
        var b = Save("Lesen " + Guid.NewGuid().ToString("N")[..6]);
        desktop.Drag(chrome, new(300, 120, 1000, 700), WindowState.Minimized);
        var before = desktop.Read();
        await Connect();
        string idA = a.Id.ToString("D"), idB = b.Id.ToString("D");
        var pc = await Pc();
        Assert.Equal("ready", (string)pc!["state"]!);
        Assert.Equal(2, pc["previews"]!.AsArray().Count);

        // Realtime is up. From now on a command has to arrive without asking for it.
        await Until(async () => await connection.Step() == TimeSpan.FromSeconds(15), 30);
        var clock = System.Diagnostics.Stopwatch.StartNew();
        var done = await Finished(await Send("start", idA));
        Assert.Equal(("done", 2, 2), ((string)done["status"]!, (int)done["arranged"]!, (int)done["total"]!));
        Assert.InRange(clock.ElapsedMilliseconds, 0, 2900);
        pc = await Pc();
        Assert.Equal((idA, true), ((string)pc!["workspace"]!, (bool)pc["canRestore"]!));

        Assert.Equal("done", (string)(await Finished(await Send("switch", idB)))["status"]!);
        desktop.Close(code);
        Assert.Equal(("partial", 1, 2), await Finished(await Send("switch", idA)) is { } part ? ((string)part["status"]!, (int)part["arranged"]!, (int)part["total"]!) : default);
        Assert.Equal("done", (string)(await Finished(await Send("end_restore", null)))["status"]!);
        var first = before.Windows.First(w => w.Key == chrome);
        Assert.Equal((first.State, first.NormalFrame), (desktop[chrome].State, desktop[chrome].NormalFrame));
        Assert.Null((await Pc())!["session"]);
    }

    [Fact]
    public async Task ARenameOnThePcArrivesInTheLibrary()
    {
        var work = Save("Alt " + Guid.NewGuid().ToString("N")[..6]);
        await Connect(withLoop: false);
        var row = $"workspaces?record_key=eq.{work.Id:D}&select=payload,revision,is_deleted";
        var before = (await Rest(row)).Body!.AsArray().Single()!;
        var next = "Neu " + Guid.NewGuid().ToString("N")[..6];
        service.Edit(new(work.Id, next, null, [.. work.Windows.Select(w => new DraftWindow(w))]));
        for (var i = 0; i < 3; i++) await connection.Step();
        var after = (await Rest(row)).Body!.AsArray().Single()!;
        // Only the name is different, and the devices see it as a newer entry.
        var expected = before["payload"]!.DeepClone();
        expected["workspace"]!["name"] = next;
        Assert.True(JsonNode.DeepEquals(expected, after["payload"]), after.ToJsonString());
        Assert.True((long)after["revision"]! > (long)before["revision"]!);
        Assert.Equal((next, false), (service.Find(work.Id)!.Name, service.Find(work.Id)!.IsRenamed));
        Assert.Equal(work.Id.ToString("D"), (string)Assert.Single((await Pc())!["previews"]!.AsArray())!["workspace"]!);
    }

    [Fact]
    public async Task ADoubleTapIsOneStart()
    {
        var work = Save("Doppelt " + Guid.NewGuid().ToString("N")[..6]);
        await Connect(withLoop: false);
        var request = Guid.NewGuid();
        var both = await Task.WhenAll(Send("start", work.Id.ToString("D"), request), Send("start", work.Id.ToString("D"), request));
        Assert.Equal(["open", "open"], both.Select(b => (string)b["status"]!));
        // Tapped again on the same phone, with a request of its own: still the first one.
        Assert.Equal(request, (Guid)(await Send("start", work.Id.ToString("D")))["request"]!);
        await Task.WhenAll(connection.TakeCommand(), connection.TakeCommand());
        Assert.Equal("done", (string)(await Finished(both[0]))["status"]!);
        Assert.Equal(2, desktop.Log.Count(l => l.StartsWith("place")));
    }

    [Fact]
    public async Task ALockedPcRefusesAndACloseSaysOffline()
    {
        var work = Save("Gesperrt " + Guid.NewGuid().ToString("N")[..6]);
        await Connect(withLoop: false);
        desktop.IsUsable = false;
        await connection.Step();
        Assert.Equal("locked", (string)(await Pc())!["state"]!);
        Assert.Equal("locked", (string)(await Send("start", work.Id.ToString("D")))["reason"]!);
        await connection.Sleep(TimeSpan.FromSeconds(3));
        Assert.Equal("offline", (string)(await Pc())!["state"]!);
        Assert.Equal("refused", (string)(await Send("start", work.Id.ToString("D")))["status"]!);
        Assert.Empty(desktop.Log);
    }

    [Fact]
    public async Task ASessionSurvivesARestartAndDisconnectingEndsIt()
    {
        var work = Save("Neustart " + Guid.NewGuid().ToString("N")[..6]);
        await Connect(withLoop: false);
        await connection.DisposeAsync();
        service = new(desktop, folder.Store);
        cloud = new(vault, Url, Key);
        connection = new(service, cloud, folder.Store, name);
        await connection.Step();
        Assert.Equal(ConnectionStatus.Connected, connection.Status);
        var rows = (await Rest($"workspaces?select=record_key&record_key=eq.{work.Id:D}")).Body!.AsArray();
        Assert.Single(rows);

        var kept = vault.Secret;
        connection.Disconnect();
        await connection.Step();
        Assert.Null(vault.Secret);
        Assert.Null(await Pc());
        // A stolen copy of the old session is worthless now.
        var thief = new SupabaseCloud(new Memory { Secret = kept }, Url, Key);
        Assert.Contains((await Assert.ThrowsAsync<CloudException>(() => thief.Connect(Guid.NewGuid(), "Kopie"))).Failure, new[] { CloudFailure.Denied, CloudFailure.SignedOut });
        // The library keeps what templates may point to, and signing in again makes no copy.
        await Connect(withLoop: false);
        Assert.Single((await Rest($"workspaces?select=record_key&record_key=eq.{work.Id:D}")).Body!.AsArray());
    }

    [Fact]
    public async Task AStrangerSeesAndDoesNothing()
    {
        Save("Privat " + Guid.NewGuid().ToString("N")[..6]);
        await Connect(withLoop: false);
        var stranger = await Login(Stranger);
        Assert.NotEqual(HttpStatusCode.OK, (await Rest("rpc/pc_overview", new { }, stranger)).Status);
        foreach (var table in new[] { "pc_devices", "pc_previews", "pc_commands", "workspaces" })
        {
            Assert.Equal(0, (await Rest($"{table}?select=*", token: stranger)).Body is JsonArray rows ? rows.Count : 0);
            // Not even the owner writes past the functions.
            if (table != "workspaces") Assert.NotEqual(HttpStatusCode.Created, (await Rest(table, new { name = "x" })).Status);
        }
        var foreign = new SupabaseCloud(new Memory(), Url, Key);
        await foreign.SignIn(Stranger, Password);
        Assert.Equal(CloudFailure.Denied, (await Assert.ThrowsAsync<CloudException>(() => foreign.Connect(Guid.NewGuid(), "Fremd"))).Failure);
    }

    [Fact]
    public async Task AWrongPasswordIsNamed() =>
        Assert.Equal(CloudFailure.WrongCredentials, (await Assert.ThrowsAsync<CloudException>(() => connection.SignIn(Owner, "falsch-" + Guid.NewGuid()))).Failure);

    [Fact]
    public async Task ARenameOnTheIPadArrivesThroughRealtime()
    {
        var work = Save("Alt " + Guid.NewGuid().ToString("N")[..6]);
        await Connect();
        await Until(async () => await connection.Step() == TimeSpan.FromSeconds(15), 30);
        var id = work.Id.ToString("D");
        var renamed = "Neu " + Guid.NewGuid().ToString("N")[..6];
        var (status, body) = await Rest($"workspaces?record_key=eq.{id}", new { revision = 2, payload = new { version = 1, position = 0, isArchived = false, workspace = new { id, name = renamed, symbol = "display" } } }, method: HttpMethod.Patch);
        Assert.True((int)status is 200 or 204, $"{status} {body}");
        await Until(() => Task.FromResult(service.Find(work.Id)!.Name == renamed), 5);
    }
}

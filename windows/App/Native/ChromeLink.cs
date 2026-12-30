using System.Buffers.Binary;
using System.IO;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Win32;

namespace PersonalOS.Companion.Native;

/// <summary>
/// The connection to the extension in Chrome. Chrome starts this program a second time and talks to it through its
/// input and output; the companion reaches that one through a pipe that only this user can open. No network.
/// </summary>
internal static class ChromeLink
{
    public const string Origin = "chrome-extension://moickgjcbpnjohdidpfmmncpadjdlema/";
    private const string HostName = "com.personalos.companion";
    private const int MaxMessage = 8 * 1024 * 1024;
    /// <summary>Tests use a name of their own, for the browser they start.</summary>
    private static string Name => Environment.GetEnvironmentVariable("PERSONAL_OS_CHROME") is { Length: > 0 } name ? name : "Main";
    private static string Prefix => $"PersonalOS.Chrome.{Name}.";
    /// <summary>Where the companion itself can be told something.</summary>
    private static string Desk => $"PersonalOS.Desk.{Name}";

    // MARK: Asking, in the companion

    /// <summary>Null if no extension answers.</summary>
    public static BrowserSnapshot? Read(DesktopSnapshot desktop)
    {
        var windows = new List<BrowserWindow>();
        var (isThere, isOutdated) = (false, false);
        // One for every Chrome profile that has the extension.
        foreach (var (link, answer) in Ask(new() { ["type"] = "read" }))
        {
            if (answer["windows"] is not JsonArray found) continue;
            // Before version 2.0 windows and tabs had no numbers.
            if ((int?)answer["version"] is not >= 2) { isOutdated = true; continue; }
            isThere = true;
            foreach (var window in found)
                windows.Add(new(link, (int)window!["id"]!, new((int?)window["left"] ?? 0, (int?)window["top"] ?? 0, (int?)window["width"] ?? 0, (int?)window["height"] ?? 0),
                    (string?)window["state"] switch { "maximized" => WindowState.Maximized, "minimized" => WindowState.Minimized, "normal" => WindowState.Normal, _ => null },
                    [.. window["tabs"]!.AsArray().Select(t => new BrowserTab((int)t!["id"]!, (string)t["url"]!, (string)t["title"]!, (bool)t["active"]!))]));
        }
        return isThere ? new(Browser.Assign(desktop, windows)) : isOutdated ? new([], IsOutdated: true) : null;
    }

    /// <summary>Opens the tabs of a workspace from before version 13.3 in a window of their own.</summary>
    /// <returns>False if Chrome isn't running or has no extension.</returns>
    public static bool Open(WindowContent content) =>
        Ask(new() { ["type"] = "open", ["tabs"] = List(content.Tabs!), ["active"] = content.ActiveTab }, isForOne: true).Any(a => a.Answer["done"] is not null);

    /// <summary>A Chrome that was just started shows the first tab. The extension brings the right one to the front once it is awake.</summary>
    public static async Task ActivateLater(WindowContent content)
    {
        for (var attempt = 0; attempt < 50; attempt++)
        {
            await Task.Delay(300);
            if (Ask(new() { ["type"] = "activate", ["tabs"] = List(content.Tabs!), ["active"] = content.ActiveTab }).Any(a => (bool?)a.Answer["done"] == true)) return;
        }
    }

    /// <summary>Brings a page to the front in a window that is known for certain.</summary>
    public static bool Show(BrowserWindow window, PageTarget page, bool isFresh) =>
        Ask(new() { ["type"] = "show", ["window"] = window.Id, ["url"] = page.Url, ["course"] = page.Kind == PageKind.Course ? Describe(page) : null, ["isFresh"] = isFresh }, link: window.Link)
            .Any(a => (bool?)a.Answer["done"] == true);

    public static LinkResult Link(PageTarget page, TabChoice? tab)
    {
        var answers = Ask(new() { ["type"] = "link", ["course"] = Describe(page), ["tab"] = tab?.Tab }, isForOne: true, tab?.Link);
        return answers.FirstOrDefault().Answer is not { } answer || (bool?)answer["done"] != true ? LinkResult.Unreachable
            : (bool?)answer["access"] == true ? LinkResult.Done : LinkResult.NeedsAccess;
    }

    public static void Keep(IReadOnlyList<PageTarget> pages) => Ask(new() { ["type"] = "keep", ["courses"] = Describe(pages) });

    private static JsonArray List(IEnumerable<string> texts) => new([.. texts.Select(t => JsonValue.Create(t))]);

    private static JsonArray Describe(IEnumerable<PageTarget> pages) => new([.. pages.Select(Describe)]);

    private static JsonObject Describe(PageTarget page) => new()
    {
        ["id"] = page.Id, ["url"] = page.Url, ["title"] = page.Title,
        ["spot"] = page.Spot is { } s ? new JsonObject { ["y"] = s.Y, ["height"] = s.Height, ["tag"] = s.Tag, ["text"] = s.Text, ["nth"] = s.Nth, ["offset"] = s.Offset } : null,
    };

    // MARK: Being told, in the companion

    /// <summary>Takes in what the extension has learned about the courses, until it is stopped.</summary>
    public static async Task Listen(CompanionService service, Action<Exception> failed, CancellationToken stop)
    {
        // Whatever happened while the companion was away waits in the extension.
        _ = Task.Run(() => Keep(service.Courses), stop);
        while (!stop.IsCancellationRequested)
        {
            try
            {
                await using var pipe = new NamedPipeServerStream(Desk, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await pipe.WaitForConnectionAsync(stop);
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(stop);
                limit.CancelAfter(TimeSpan.FromSeconds(3));
                if (await Read(pipe, limit.Token) is not { } message) continue;
                JsonObject answer;
                try { answer = TakeIn(service, JsonNode.Parse(message)!); }
                catch (Exception error) when (error is JsonException or InvalidOperationException or FormatException or NullReferenceException) { answer = new() { ["error"] = "unknown" }; }
                await Write(pipe, Encoding.UTF8.GetBytes(answer.ToJsonString()), limit.Token);
                pipe.WaitForPipeDrain();
            }
            catch (OperationCanceledException) { }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                // Another one is just leaving, for example the version before this one.
                if (error is UnauthorizedAccessException) failed(error);
                try { await Task.Delay(500, stop); }
                catch (OperationCanceledException) { }
            }
        }
    }

    internal static JsonObject TakeIn(CompanionService service, JsonNode message)
    {
        if ((string?)message["type"] == "hello") return new() { ["courses"] = Describe(service.Courses) };
        if ((string?)message["type"] != "record") return new() { ["error"] = "unknown" };
        var spot = message["spot"] is { } s ? new ReadingSpot((double)s["y"]!, (double)s["height"]!, (string)s["tag"]!, (string)s["text"]!, (int)s["nth"]!, (double)s["offset"]!) : null;
        var change = (string?)message["change"] == "saved" ? ReadingChange.Saved : ReadingChange.Learned;
        return new() { ["course"] = service.Record(Guid.Parse((string)message["target"]!), change, (string)message["url"]!, (string?)message["title"] ?? "", spot) is { } page ? Describe(page) : null };
    }

    /// <param name="link">Only this connection.</param>
    private static List<(string Link, JsonNode Answer)> Ask(JsonObject request, bool isForOne = false, string? link = null)
    {
        var answers = new List<(string, JsonNode)>();
        string[] pipes;
        try { pipes = [.. Directory.GetFiles(@"\\.\pipe\").Select(p => Path.GetFileName(p))
            .Where(n => n.StartsWith(Prefix, StringComparison.Ordinal) && (link is null || n == link))]; }
        catch (IOException) { return answers; }
        foreach (var name in pipes)
        {
            try
            {
                using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(4));
                var answer = Task.Run(async () =>
                {
                    await using var pipe = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                    await pipe.ConnectAsync(500, limit.Token);
                    await Write(pipe, Encoding.UTF8.GetBytes(request.ToJsonString()), limit.Token);
                    return await Read(pipe, limit.Token);
                }).GetAwaiter().GetResult();
                if (answer is not null && JsonNode.Parse(answer) is { } node) answers.Add((name, node));
            }
            catch (Exception error) when (error is IOException or TimeoutException or OperationCanceledException or JsonException or UnauthorizedAccessException) { }
            if (isForOne && answers.Count > 0) break;
        }
        return answers;
    }

    // MARK: Passing on, in the process Chrome started

    public static bool IsStartedByChrome(string[] arguments) => arguments is [Origin, ..];

    /// <summary>Lives as long as the extension.</summary>
    public static async Task Pass()
    {
        await using var input = Console.OpenStandardInput();
        await using var output = Console.OpenStandardOutput();
        var waiting = new Dictionary<int, TaskCompletionSource<byte[]>>();
        using var sending = new SemaphoreSlim(1, 1);
        var ended = Listen();
        var number = 0;
        while (!ended.IsCompleted)
        {
            await using var pipe = new NamedPipeServerStream(Prefix + Environment.ProcessId, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            using var stop = new CancellationTokenSource();
            var connection = pipe.WaitForConnectionAsync(stop.Token);
            if (await Task.WhenAny(connection, ended) == ended) return;
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(4));
            try
            {
                await connection;
                if (await Read(pipe, limit.Token) is not { } request) continue;
                var message = JsonNode.Parse(request)!.AsObject();
                var id = ++number;
                message["id"] = id;
                var answer = new TaskCompletionSource<byte[]>(TaskCreationOptions.RunContinuationsAsynchronously);
                lock (waiting) waiting[id] = answer;
                await Send(message);
                await Write(pipe, await answer.Task.WaitAsync(limit.Token), limit.Token);
                pipe.WaitForPipeDrain();
            }
            catch (Exception error) when (error is IOException or OperationCanceledException or JsonException or InvalidOperationException) { }
            finally { lock (waiting) waiting.Remove(number); }
        }

        async Task Listen()
        {
            try
            {
                while (await Read(input, CancellationToken.None) is { } message)
                {
                    var node = JsonNode.Parse(message)!;
                    if (node["ask"] is JsonValue ask) _ = Deliver((int)ask, message);
                    else if (node["id"] is JsonValue id)
                        lock (waiting) waiting.GetValueOrDefault((int)id)?.TrySetResult(message);
                }
            }
            catch (Exception error) when (error is IOException or JsonException) { }
        }

        // The other way: the extension has something to say to the companion.
        async Task Deliver(int number, byte[] message)
        {
            JsonObject answer;
            try
            {
                using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(3));
                await using var pipe = new NamedPipeClientStream(".", Desk, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await pipe.ConnectAsync(1500, limit.Token);
                await Write(pipe, message, limit.Token);
                answer = JsonNode.Parse(await Read(pipe, limit.Token) ?? throw new IOException("No answer"))!.AsObject();
            }
            catch (Exception error) when (error is IOException or TimeoutException or OperationCanceledException or JsonException or UnauthorizedAccessException) { answer = new() { ["error"] = "away" }; }
            answer["answer"] = number;
            try { await Send(answer); }
            catch (Exception error) when (error is IOException or ObjectDisposedException) { }
        }

        // Two messages must not run into each other.
        async Task Send(JsonObject message)
        {
            await sending.WaitAsync();
            try { await Write(output, Encoding.UTF8.GetBytes(message.ToJsonString()), CancellationToken.None); }
            finally { sending.Release(); }
        }
    }

    // Both ways as Chrome does it: the length in four bytes, then the text.
    private static async Task Write(Stream stream, byte[] text, CancellationToken stop)
    {
        var message = new byte[4 + text.Length];
        BinaryPrimitives.WriteInt32LittleEndian(message, text.Length);
        text.CopyTo(message, 4);
        await stream.WriteAsync(message, stop);
        await stream.FlushAsync(stop);
    }

    private static async Task<byte[]?> Read(Stream stream, CancellationToken stop)
    {
        var length = new byte[4];
        if (await stream.ReadAtLeastAsync(length, 4, throwOnEndOfStream: false, stop) < 4) return null;
        var size = BinaryPrimitives.ReadInt32LittleEndian(length);
        if (size is < 0 or > MaxMessage) throw new IOException("Too long");
        var text = new byte[size];
        await stream.ReadExactlyAsync(text, stop);
        return text;
    }

    // MARK: Making it known

    /// <summary>Tells Chrome, for this user only, which program belongs to the extension.</summary>
    public static void Register(string program, string folder, string browser = @"Software\Google\Chrome")
    {
        Directory.CreateDirectory(folder);
        var file = Path.Combine(folder, "chrome.json");
        File.WriteAllText(file, new JsonObject
        {
            ["name"] = HostName, ["description"] = "Personal OS", ["path"] = program, ["type"] = "stdio", ["allowed_origins"] = new JsonArray(Origin),
        }.ToJsonString());
        using var key = Registry.CurrentUser.CreateSubKey($@"{browser}\NativeMessagingHosts\{HostName}");
        key.SetValue("", file);
    }
}

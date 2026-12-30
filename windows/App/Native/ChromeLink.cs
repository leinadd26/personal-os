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
    private static string Prefix => "PersonalOS.Chrome." + (Environment.GetEnvironmentVariable("PERSONAL_OS_CHROME") is { Length: > 0 } name ? name : "Main") + ".";

    // MARK: Asking, in the companion

    /// <summary>Null if no extension answers.</summary>
    public static IReadOnlyDictionary<WindowKey, WindowContent>? Read(IReadOnlyList<DesktopWindow> windows)
    {
        var reported = new List<IReadOnlyList<(string, string, bool)>>();
        var isThere = false;
        // One for every Chrome profile that has the extension.
        foreach (var answer in Ask(new() { ["type"] = "read" }))
        {
            if (answer["windows"] is not JsonArray found) continue;
            isThere = true;
            foreach (var window in found)
                reported.Add([.. window!["tabs"]!.AsArray().Select(t => ((string)t!["url"]!, (string)t["title"]!, (bool)t["active"]!))]);
        }
        return isThere ? Browser.Assign(windows, reported) : null;
    }

    /// <returns>False if Chrome isn't running or has no extension.</returns>
    public static bool Open(WindowContent content) =>
        Ask(new() { ["type"] = "open", ["tabs"] = new JsonArray([.. content.Tabs!.Select(t => JsonValue.Create(t))]), ["active"] = content.ActiveTab }, isForOne: true)
            .Any(a => a["done"] is not null);

    /// <summary>A Chrome that was just started shows the first tab. The extension brings the right one to the front once it is awake.</summary>
    public static async Task ActivateLater(WindowContent content)
    {
        for (var attempt = 0; attempt < 50; attempt++)
        {
            await Task.Delay(300);
            if (Ask(new() { ["type"] = "activate", ["count"] = content.Tabs!.Count, ["active"] = content.ActiveTab }).Any(a => (bool?)a["done"] == true)) return;
        }
    }

    private static List<JsonNode> Ask(JsonObject request, bool isForOne = false)
    {
        var answers = new List<JsonNode>();
        string[] pipes;
        try { pipes = [.. Directory.GetFiles(@"\\.\pipe\").Select(p => Path.GetFileName(p)).Where(n => n.StartsWith(Prefix, StringComparison.Ordinal))]; }
        catch (IOException) { return answers; }
        foreach (var name in pipes)
        {
            try
            {
                using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(2));
                var answer = Task.Run(async () =>
                {
                    await using var pipe = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                    await pipe.ConnectAsync(500, limit.Token);
                    await Write(pipe, Encoding.UTF8.GetBytes(request.ToJsonString()), limit.Token);
                    return await Read(pipe, limit.Token);
                }).GetAwaiter().GetResult();
                if (answer is not null && JsonNode.Parse(answer) is { } node) answers.Add(node);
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
        var ended = Listen();
        var number = 0;
        while (!ended.IsCompleted)
        {
            await using var pipe = new NamedPipeServerStream(Prefix + Environment.ProcessId, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
            using var stop = new CancellationTokenSource();
            var connection = pipe.WaitForConnectionAsync(stop.Token);
            if (await Task.WhenAny(connection, ended) == ended) return;
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(3));
            try
            {
                await connection;
                if (await Read(pipe, limit.Token) is not { } request) continue;
                var message = JsonNode.Parse(request)!.AsObject();
                var id = ++number;
                message["id"] = id;
                var answer = new TaskCompletionSource<byte[]>(TaskCreationOptions.RunContinuationsAsynchronously);
                lock (waiting) waiting[id] = answer;
                await Write(output, Encoding.UTF8.GetBytes(message.ToJsonString()), limit.Token);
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
                    if (JsonNode.Parse(message)?["id"] is JsonValue id)
                        lock (waiting) waiting.GetValueOrDefault((int)id)?.TrySetResult(message);
            }
            catch (Exception error) when (error is IOException or JsonException) { }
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

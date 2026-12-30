using System.Diagnostics;
using System.Net;
using System.Net.Http;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Win32;
using PersonalOS.Companion.Native;

namespace PersonalOS.Companion.Tests;

/// <summary>
/// A real Chromium with the real extension, the real program between them and a real companion. Only two things of
/// the extension are different: the two minutes are seconds, and the access to the test site is given already, because
/// nobody can click on Chrome's question here.
/// </summary>
public sealed partial class RealContentTests
{
    private const int ReadingSeconds = 5;

    private sealed class RealBrowser : IDisposable
    {
        private static readonly string[] Registries = [@"Software\Chromium", @"Software\Google\Chrome for Testing"];
        private readonly HttpListener server = new();
        private readonly HttpClient http = new();
        private readonly TemporaryFolder folder;
        private readonly string exe = Environment.GetEnvironmentVariable("CHROME_EXE")!;
        private readonly int debugging = Random.Shared.Next(20000, 40000);
        public int Port { get; } = Random.Shared.Next(41000, 60000);
        public string Site => $"http://localhost:{Port}/";

        public RealBrowser(TemporaryFolder folder)
        {
            this.folder = folder;
            Environment.SetEnvironmentVariable("PERSONAL_OS_CHROME", "Test" + Guid.NewGuid().ToString("N")[..8]);
            foreach (var registry in Registries) ChromeLink.Register(Environment.GetEnvironmentVariable("E2E_EXE") ?? Path.Combine(AppContext.BaseDirectory, "PersonalOS.exe"), folder.Path, registry);
            var extension = Directory.CreateDirectory(Path.Combine(folder.Path, "erweiterung")).FullName;
            foreach (var file in Directory.GetFiles(Environment.GetEnvironmentVariable("EXTENSION")!)) File.Copy(file, Path.Combine(extension, Path.GetFileName(file)));
            Replace("hintergrund.js", "READING_TIME = 120_000", $"READING_TIME = {ReadingSeconds}_000");
            Replace("manifest.json", "\"optional_host_permissions\": [\n    \"https://*/*\",\n    \"http://*/*\"", "\"host_permissions\": [\n    \"http://localhost/*\"");
            server.Prefixes.Add(Site);
            server.Prefixes.Add($"http://127.0.0.1:{Port}/");
            server.Start();
            _ = Task.Run(Serve);

            void Replace(string name, string old, string next)
            {
                var path = Path.Combine(extension, name);
                var text = File.ReadAllText(path).Replace("\r\n", "\n");
                Assert.Contains(old, text);
                File.WriteAllText(path, text.Replace(old, next));
            }
        }

        private async Task Serve()
        {
            while (server.IsListening)
            {
                var call = await server.GetContextAsync();
                var name = call.Request.Url!.AbsolutePath[1..];
                var text = new StringBuilder($"<!doctype html><meta charset=utf-8><title>Seite {name}</title><style>body{{margin:0 auto;max-width:640px;font:17px/1.6 Georgia,serif;color:#272838}}header{{position:sticky;top:0;background:#fff;padding:12px 0}}</style><header>Kurs · {name}</header><h1>{name}</h1><div id=spaeter></div>");
                if (name.StartsWith("kurs"))
                    for (var i = 1; i <= 40; i++) text.Append($"<h2>Abschnitt {i}</h2><p>Übung</p><p>Absatz {i} von {name}. Eine Liste merkt sich mehrere Werte in fester Reihenfolge, und jeder davon hat eine Nummer.</p>");
                // A picture that arrives late and pushes everything down.
                text.Append("<script>setTimeout(()=>{document.getElementById('spaeter').style.height='420px'},900)</script>");
                // The browser may have gone on already.
                try
                {
                    call.Response.ContentType = "text/html; charset=utf-8";
                    call.Response.Close(Encoding.UTF8.GetBytes(text.ToString()), false);
                }
                catch (HttpListenerException) { }
            }
        }

        public void Start(params string[] more)
        {
            var call = new ProcessStartInfo(exe) { UseShellExecute = false };
            foreach (var argument in (string[])[$"--user-data-dir={Path.Combine(folder.Path, "profil")}", $"--load-extension={Path.Combine(folder.Path, "erweiterung")}", $"--remote-debugging-port={debugging}",
                "--no-first-run", "--no-default-browser-check", "--disable-features=CalculateNativeWinOcclusion", "--lang=de", .. more]) call.ArgumentList.Add(argument);
            Process.Start(call)!.Dispose();
        }

        /// <summary>One question to a page or to the extension.</summary>
        public async Task<JsonNode> Ask(string address, string method, JsonObject? parameters = null)
        {
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(15));
            var targets = JsonNode.Parse(await http.GetStringAsync($"http://127.0.0.1:{debugging}/json/list", limit.Token))!.AsArray();
            var target = targets.FirstOrDefault(t => ((string)t!["url"]!).Contains(address)) ?? throw new InvalidOperationException($"{address} is not open: {string.Join(", ", targets.Select(t => t!["url"]))}");
            using var socket = new ClientWebSocket();
            await socket.ConnectAsync(new((string)target["webSocketDebuggerUrl"]!), limit.Token);
            await socket.SendAsync(Encoding.UTF8.GetBytes(new JsonObject { ["id"] = 1, ["method"] = method, ["params"] = parameters }.ToJsonString()), WebSocketMessageType.Text, true, limit.Token);
            while (true)
            {
                using var text = new MemoryStream();
                var part = new byte[65536];
                WebSocketReceiveResult result;
                do { result = await socket.ReceiveAsync(part, limit.Token); text.Write(part, 0, result.Count); } while (!result.EndOfMessage);
                var answer = JsonNode.Parse(text.ToArray())!;
                if ((int?)answer["id"] == 1) return answer["result"] ?? throw new InvalidOperationException(answer.ToJsonString());
            }
        }

        public async Task<JsonNode?> Run(string address, string script)
        {
            var answer = await Ask(address, "Runtime.evaluate", new() { ["expression"] = script, ["awaitPromise"] = true, ["returnByValue"] = true });
            if (answer["exceptionDetails"] is { } error) throw new InvalidOperationException(error.ToJsonString());
            return answer["result"]!["value"];
        }

        public Task<JsonNode?> Extension(string script) => Run("hintergrund.js", $"(async()=>{{{script}}})()");

        /// <summary>Whether somebody sits in front of this PC, and what is in front, must not decide about the result.</summary>
        public Task BeThere(bool isActive = true) => Extension($$"""
            chrome.idle.queryState = async () => "{{(isActive ? "active" : "idle")}}";
            chrome.windows.myLast ??= chrome.windows.getLastFocused.bind(chrome.windows);
            chrome.windows.getLastFocused = async (o) => ({ ...(await chrome.windows.get(globalThis.front, o)), focused: true });
            """);

        public async Task Click(string address, double x, double y, int count = 1)
        {
            foreach (var type in new[] { "mouseMoved", "mousePressed", "mouseReleased" })
                await Ask(address, "Input.dispatchMouseEvent", new() { ["type"] = type, ["x"] = x, ["y"] = y, ["button"] = type == "mouseMoved" ? "none" : "left", ["clickCount"] = type == "mouseMoved" ? 0 : count });
        }

        public Task Move(string address, double x, double y) => Ask(address, "Input.dispatchMouseEvent", new() { ["type"] = "mouseMoved", ["x"] = x, ["y"] = y });

        /// <summary>All of the ribbon, as text.</summary>
        public async Task<string?> Ribbon(string address)
        {
            var root = (await Ask(address, "DOM.getDocument", new() { ["depth"] = -1, ["pierce"] = true }))["root"]!;
            var text = root.ToJsonString(new JsonSerializerOptions { Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping });
            var at = text.IndexOf("PERSONAL-OS-LESEZEICHEN", StringComparison.Ordinal);
            return at < 0 ? null : text[at..];
        }

        public async Task Shoot(string address, string name)
        {
            if (Environment.GetEnvironmentVariable("SHOTS") is not { Length: > 0 } shots) return;
            Directory.CreateDirectory(shots);
            File.WriteAllBytes(Path.Combine(shots, name + ".png"), Convert.FromBase64String((string)(await Ask(address, "Page.captureScreenshot"))["data"]!));
        }

        public void Dispose()
        {
            Environment.SetEnvironmentVariable("PERSONAL_OS_CHROME", null);
            foreach (var registry in Registries) Registry.CurrentUser.DeleteSubKeyTree(registry + @"\NativeMessagingHosts\com.personalos.companion", false);
            server.Stop();
            http.Dispose();
        }
    }

    private static async Task Eventually(Func<Task<bool>> isTrue, string what, int seconds = 15)
    {
        var clock = Stopwatch.StartNew();
        Exception? last = null;
        while (clock.Elapsed.TotalSeconds < seconds)
        {
            try { if (await isTrue()) return; }
            catch (Exception error) when (error is InvalidOperationException or HttpRequestException or WebSocketException or OperationCanceledException) { last = error; }
            await Task.Delay(150);
        }
        Assert.Fail($"{what} {last?.Message}");
    }

    [ProgramFact("CHROME_EXE")]
    public async Task ChromeOpensTheTabsOfAnOldWorkspace()
    {
        programs.Add(Environment.GetEnvironmentVariable("CHROME_EXE")!);
        using var browser = new RealBrowser(folder);
        Assert.Null(ChromeLink.Read(desktop.Read()));
        var content = new WindowContent(Tabs: [browser.Site + "Eins", browser.Site + "Zwei?a=1&b=%22x%22", browser.Site + "Drei"], ActiveTab: 1);
        var call = Programs.Call(new(Guid.NewGuid(), "chrome.exe|x", "Chrome", Environment.GetEnvironmentVariable("CHROME_EXE")!, "", "", "", RelativeRect.Full, false, null, content))!;
        browser.Start([.. call.ArgumentList]);
        _ = ChromeLink.ActivateLater(content);
        Until(() => Shows(1, content));
        // Now it is running.
        var second = new WindowContent(Tabs: [browser.Site + "Vier", browser.Site + "Fuenf"], ActiveTab: 1);
        Assert.True(ChromeLink.Open(second));
        Until(() => Shows(2, second));
        Until(() => Shows(2, content));

        BrowserWindow? Shows(int count, WindowContent wanted) => ChromeLink.Read(desktop.Read()) is { } now && now.Windows.Count == count
            ? now.Windows.FirstOrDefault(w => w.Tabs.Select(t => t.Url).SequenceEqual(wanted.Tabs!) && w.Tabs[wanted.ActiveTab].IsActive) : null;
    }

    [ProgramFact("CHROME_EXE")]
    public async Task ABookmarkFollowsTheCourse()
    {
        var exe = Environment.GetEnvironmentVariable("CHROME_EXE")!;
        programs.Add(exe);
        using var browser = new RealBrowser(folder);
        using var data = new TemporaryFolder();
        var (three, four, five) = (browser.Site + "kurs/3", browser.Site + "kurs/4", browser.Site + "kurs/5");

        // Two windows of the same size with thirteen tabs each and the same title in front. The course is somewhere in the first.
        browser.Start(browser.Site + "andere/0");
        Until(() => ChromeLink.Read(desktop.Read())?.Windows.Count == 1 ? "da" : null);
        var windows = (await browser.Extension($$"""
            const site = "{{browser.Site}}";
            const [first] = await chrome.windows.getAll();
            await chrome.windows.update(first.id, { state: "normal", left: 60, top: 60, width: 900, height: 700 });
            for (let i = 1; i < 12; i++) await chrome.tabs.create({ windowId: first.id, url: site + (i === 7 ? "kurs/3" : "andere/" + i), active: false });
            const second = await chrome.windows.create({ url: Array.from({ length: 12 }, (_, i) => site + "andere/" + i), left: 860, top: 160, width: 900, height: 700, focused: false });
            globalThis.front = first.id;
            const [start] = await chrome.tabs.query({ windowId: first.id, index: 0 });
            if (!start.title.startsWith("Seite")) await chrome.tabs.update(start.id, { url: site + "andere/0" });
            return [first.id, second.id];
            """))!.AsArray().Select(w => (int)w!).ToList();
        await browser.BeThere();
        Look = () => string.Join(" / ", (ChromeLink.Read(desktop.Read())?.Windows ?? []).Select(w => $"{w.Bounds} {w.State} {w.Key} {string.Join(",", w.Tabs.Select(t => t.Title + t.Url[^8..]))}")) + string.Join(" / ", desktop.Read().Windows.Select(w => $"{w.Frame} {w.Key}"));
        Until(() => ChromeLink.Read(desktop.Read()) is { } now && now.Windows.Count == 2 && now.Windows.All(w => w.Key is not null && w.Tabs.Count == 12 && w.Tabs.All(t => t.Title.StartsWith("Seite"))) ? now : null, 20);
        var seen = ChromeLink.Read(desktop.Read())!;
        var (mine, other) = (seen.Windows.Single(w => w.Id == windows[0]), seen.Windows.Single(w => w.Id == windows[1]));
        Assert.True(desktop.Read().Find(mine.Key!)!.Frame.X < desktop.Read().Find(other.Key!)!.Frame.X);

        var service = new CompanionService(desktop, data.Store);
        using var stop = new CancellationTokenSource();
        var listening = ChromeLink.Listen(service, _ => { }, stop.Token);
        var saved = service.Save("Lernen", desktop.Read().Monitors, [.. Arrangement.Capture(desktop.Read()).Where(w => w.LastSeen == mine.Key)])!;
        var tab = mine.Tabs.Single(t => t.Url == three);
        var target = new PageTarget(Guid.NewGuid(), PageKind.Course, tab.Url, tab.Title);
        saved = service.Edit(new(saved.Id, null, null, [new(saved.Windows[0] with { Content = new(Page: target) }, HasNewContent: true)]))!;
        Assert.Equal(LinkResult.Done, service.Link(target, new(mine.Link, tab.Id)));
        PageTarget Page() => service.Courses.Single(c => c.Id == target.Id);
        // A second course of its own, in the other window.
        var second = service.Save("Zweiter Kurs", desktop.Read().Monitors, [.. Arrangement.Capture(desktop.Read()).Where(w => w.LastSeen == other.Key)
            .Select(w => w with { Content = new(Page: new(Guid.NewGuid(), PageKind.Course, other.Tabs[5].Url, other.Tabs[5].Title)) })])!.Windows[0].Content!.Page!;
        Assert.Equal(LinkResult.Done, service.Link(second, new(other.Link, other.Tabs[5].Id)));
        async Task<int> Count(int window) => (int)(await browser.Extension($"return (await chrome.tabs.query({{windowId: {window}}})).length"))!;
        async Task<string> InFront() => (string)(await browser.Extension($"const t = (await chrome.tabs.query({{windowId: {windows[0]}, active: true}}))[0]; return t.pendingUrl || t.url"))!;
        async Task Launch()
        {
            var outcome = await service.Execute(new StartCommand(saved.Id, service.Find(saved.Id)!.Revision, service.Session?.Id));
            Assert.True(outcome.Kind == OutcomeKind.Done, $"{outcome.Kind} {string.Join(", ", outcome.Problems ?? [])}");
        }

        // Again and again: the same tab in the same window.
        for (var i = 0; i < 3; i++) await Launch();
        Assert.Equal((three, 12, 12), (await InFront(), await Count(windows[0]), await Count(windows[1])));
        await Eventually(async () => (await browser.Ribbon("kurs/3"))?.Contains("diese Seite ist gemerkt") == true, "ribbon");
        Assert.Null(await browser.Ribbon("andere/3"));

        // The pointer over it shows the action, and a click saves page and spot. Nothing in the page moves.
        await Task.Delay(1000);
        await browser.Run("kurs/3", "scrollTo({top: 2600, behavior: 'instant'})");
        var width = (int)(await browser.Run("kurs/3", "document.documentElement.clientWidth"))!;
        var (x, y) = (width - 22 - 18, 118);
        var layout = (string)(await browser.Run("kurs/3", "document.body.getBoundingClientRect().width + '/' + document.documentElement.scrollHeight"))!;
        await browser.Shoot("kurs/3", "50-band");
        await browser.Move("kurs/3", x, y);
        await Task.Delay(400);
        await browser.Shoot("kurs/3", "51-band-offen");
        // On the way to the menu it stays open.
        await browser.Move("kurs/3", x - 26, y - 6);
        await browser.Move("kurs/3", x - 60, y - 12);
        await Task.Delay(400);
        Assert.Contains("dock open", await browser.Ribbon("kurs/3"));
        await browser.Click("kurs/3", x - 90, 106);
        await Eventually(() => Task.FromResult(Page().Spot is not null), "saved");
        Assert.Equal(layout, (string)(await browser.Run("kurs/3", "document.body.getBoundingClientRect().width + '/' + document.documentElement.scrollHeight"))!);
        await Task.Delay(300);
        await browser.Shoot("kurs/3", "52-gespeichert");
        var place = (double)(await browser.Run("kurs/3", "[...document.querySelectorAll('h2')].find(e => e.getBoundingClientRect().top > 60).getBoundingClientRect().top"))!;
        var section = (string)(await browser.Run("kurs/3", "[...document.querySelectorAll('h2')].find(e => e.getBoundingClientRect().top > 60).textContent"))!;

        // Loaded again it starts at the top. Only the click leads back, although a picture still pushes everything down.
        await browser.Run("kurs/3", "sessionStorage.clear(); history.scrollRestoration = 'manual'; location.reload()");
        await Task.Delay(700);
        await Eventually(async () => (await browser.Ribbon("kurs/3"))?.Contains("zur gespeicherten Stelle springen") == true, "ribbon with a spot");
        Assert.Equal(0, (double)(await browser.Run("kurs/3", "scrollY"))!);
        await browser.Click("kurs/3", x, y);
        await Eventually(async () => Math.Abs((double)(await browser.Run("kurs/3", $"[...document.querySelectorAll('h2')].find(e => e.textContent === '{section}').getBoundingClientRect().top"))! - place) < 5, "jump");
        await Task.Delay(1500);
        Assert.InRange((double)(await browser.Run("kurs/3", $"[...document.querySelectorAll('h2')].find(e => e.textContent === '{section}').getBoundingClientRect().top"))! - place, -5, 5);

        // A short look ahead changes nothing, also not after closing. The next start brings chapter 3 back once.
        await browser.Run("kurs/3", "location.href = '/kurs/4'");
        await Eventually(async () => (await browser.Ribbon("kurs/4"))?.Contains("ribbon pale") == true, "pale ribbon");
        await browser.Shoot("kurs/4", "53-andere-seite");
        await Task.Delay(1500);
        await browser.Extension("const [t] = await chrome.tabs.query({ url: '*://*/kurs/4' }); await chrome.tabs.remove(t.id);");
        await Task.Delay(ReadingSeconds * 1000 + 1000);
        Assert.Equal((three, true), (Page().Url, Page().Spot is not null));
        for (var i = 0; i < 2; i++) await Launch();
        Assert.Equal((three, 12, 12), (await InFront(), await Count(windows[0]), await Count(windows[1])));
        await Eventually(async () => (await browser.Ribbon("kurs/3"))?.Contains("zur gespeicherten Stelle springen") == true, "ribbon after the start");

        // Nobody there: the time doesn't count. Then chapter 4 is really read.
        await browser.BeThere(false);
        await browser.Run("kurs/3", "location.href = '/kurs/4'");
        await Task.Delay(ReadingSeconds * 1000 + 1500);
        Assert.Equal(three, Page().Url);
        await browser.BeThere();
        await browser.Extension("await chrome.tabs.query({}); const [t] = await chrome.tabs.query({ url: '*://*/kurs/4' }); await chrome.tabs.reload(t.id);");
        await Eventually(() => Task.FromResult(Page().Url == four), "learned");
        Assert.Null(Page().Spot);
        await Eventually(async () => (await browser.Ribbon("kurs/4"))?.Contains("diese Seite ist gemerkt") == true, "ribbon on chapter 4");

        // Without loading, as many courses do it: chapter 5 saved by hand counts at once.
        await browser.Run("kurs/4", "history.pushState({}, '', '/kurs/5'); scrollTo({top: 900, behavior: 'instant'})");
        await Eventually(async () => (await browser.Ribbon("kurs/5"))?.Contains("ribbon pale") == true, "ribbon after pushState");
        await browser.Move("kurs/5", x, y);
        await Task.Delay(300);
        await browser.Click("kurs/5", x - 90, 106);
        await Eventually(() => Task.FromResult(Page().Url == five && Page().Spot is not null), "saved on chapter 5", 4);

        // An entrance and another site are never taken over.
        await browser.Run("kurs/5", "location.href = '/login'");
        await Task.Delay(ReadingSeconds * 1000 + 1500);
        await browser.Run("/login", $"location.href = 'http://127.0.0.1:{browser.Port}/kurs/6'");
        await Task.Delay(ReadingSeconds * 1000 + 1500);
        Assert.Equal(five, Page().Url);
        await browser.Run("kurs/6", $"location.href = '{five}'");
        await Eventually(async () => (await browser.Ribbon("kurs/5"))?.Contains("zur gespeicherten Stelle") == true, "ribbon back");

        // The companion is away: nothing is lost, it arrives later.
        stop.Cancel();
        await listening;
        await browser.Move("kurs/5", x, y);
        await Task.Delay(300);
        await browser.Shoot("kurs/5", "54-zwei-aktionen");
        await browser.Click("kurs/5", x - 90, 143);
        await Task.Delay(2500);
        Assert.NotNull(Page().Spot);
        var later = new CompanionService(desktop, data.Store);
        using var stopLater = new CancellationTokenSource();
        listening = ChromeLink.Listen(later, _ => { }, stopLater.Token);
        await Eventually(() => Task.FromResult(later.Courses.Single(c => c.Id == target.Id) is { Spot: null, Url: var url } && url == five), "arrived later");
        service = later;
        Assert.Equal(second, service.Courses.Single(c => c.Id == second.Id));
        await browser.Extension($"await chrome.tabs.update({other.Tabs[5].Id}, {{ url: '{browser.Site}kurs/zwei', active: true }}); globalThis.front = {windows[1]};");
        await Eventually(() => Task.FromResult(service.Courses.Single(c => c.Id == second.Id).Url.EndsWith("kurs/zwei")), "second course");
        Assert.Equal(five, Page().Url);

        // The browser is started again and brings back its tabs: the course finds its tab by itself, and a start opens nothing twice.
        await browser.Extension($"await chrome.windows.remove({windows[1]})");
        foreach (var process in Process.GetProcesses().Where(p => !others.Contains(p.Id)).ToList())
            try { if (programs.Contains(process.MainModule?.FileName ?? "", StringComparer.OrdinalIgnoreCase)) process.CloseMainWindow(); }
            catch (Exception error) when (error is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        Until(() => desktop.Read().Windows.Count == 0 ? "zu" : null);
        await Task.Delay(1500);
        browser.Start("--restore-last-session");
        Until(() => ChromeLink.Read(desktop.Read())?.Windows.Sum(w => w.Tabs.Count) == 12 ? "wieder da" : null);
        await Eventually(async () => (await browser.Ribbon("kurs/5"))?.Contains("diese Seite ist gemerkt") == true, "ribbon after the restart");
        windows = [ChromeLink.Read(desktop.Read())!.Windows.Single().Id];
        for (var i = 0; i < 2; i++) await Launch();
        Assert.Equal((five, 12), (await InFront(), await Count(windows[0])));
        stopLater.Cancel();
        await listening;
    }
}

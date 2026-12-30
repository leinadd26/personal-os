using System.Diagnostics;

namespace PersonalOS.Companion.Core;

/// <summary>How long opened programs may take. Whoever asked from the iPhone waits 45 seconds at most.</summary>
public sealed record Patience
{
    public TimeSpan Limit { get; init; } = TimeSpan.FromSeconds(30);
    /// <summary>How long a new window has to stay before it counts.</summary>
    public TimeSpan Steady { get; init; } = TimeSpan.FromMilliseconds(700);
    /// <summary>How long a browser may take until it says what is open in it.</summary>
    public TimeSpan Browser { get; init; } = TimeSpan.FromSeconds(6);
    public TimeSpan Pause { get; init; } = TimeSpan.FromMilliseconds(120);
}

/// <summary>Opens programs and finds the windows that come of it.</summary>
/// <param name="before">Windows that were there before. They never count as new.</param>
internal sealed class Opening(IDesktop desktop, Patience patience, IEnumerable<WindowKey> before)
{
    private readonly HashSet<WindowKey> known = [.. before];
    private readonly Dictionary<WindowKey, long> firstSeen = [];
    private readonly Stopwatch clock = new();

    /// <summary>
    /// Several windows of one program are opened one after the other: many bring back all of theirs by themselves.
    /// </summary>
    public IReadOnlyList<WindowMatch> Open(IReadOnlyList<SavedWindow> wanted)
    {
        clock.Start();
        var programs = wanted.GroupBy(w => w.AppId, StringComparer.OrdinalIgnoreCase).Select(g => g.OrderBy(w => w.Content is null).ToList()).ToList();
        var asked = programs.ToDictionary(p => p, p => desktop.Open(p[0]) ? 1 : 0);
        // How many windows there have to be before the last request counts as answered.
        var needed = programs.ToDictionary(p => p, _ => 1);
        return Wait([.. programs.Where(p => asked[p] > 0)], (program, windows) =>
        {
            var missing = program.Where(w => w.Content?.Project is not null && !windows.Any(o => ShowsProjectOf(w, o))).ToList();
            var isAnswered = windows.Count >= needed[program] || program[asked[program] - 1].Content?.Project is not null && !missing.Contains(program[asked[program] - 1]);
            if (!isAnswered) return false;
            // With several windows, only the browser itself can say which one has the page. It needs a moment to get there.
            if (program.Any(w => w.Content?.Page is not null) && !IsBrowserReady()) return false;
            // A project or tabs have to be asked for, even if the program brought enough windows of its own.
            for (; asked[program] < program.Count; asked[program]++)
            {
                var next = program[asked[program]];
                if (next.Content?.Project is not null ? !missing.Contains(next) : next.Content is null && windows.Count >= program.Count) continue;
                asked[program]++;
                needed[program] = windows.Count + 1;
                desktop.Open(next);
                return false;
            }
            return windows.Count >= program.Count && missing.Count == 0;
        });
    }

    private bool ShowsProjectOf(SavedWindow saved, DesktopWindow window) =>
        saved.Content?.Project is { } project && string.Equals(project, desktop.ProjectOf(window.AppId, window.Title), StringComparison.OrdinalIgnoreCase);

    private BrowserSnapshot? browser;
    private long? browserDue;

    /// <summary>Or doesn't answer in time, because it has no extension.</summary>
    private bool IsBrowserReady()
    {
        browserDue ??= clock.ElapsedMilliseconds + (long)patience.Browser.TotalMilliseconds;
        browser = desktop.ReadBrowser(desktop.Read());
        return browser is { IsOutdated: true } or { Windows.Count: > 0 } || clock.ElapsedMilliseconds >= browserDue;
    }

    private bool ShowsPageOf(SavedWindow saved, DesktopWindow window) =>
        saved.Content?.Page is { } page && browser?.Find(window.Key) is { } there && there.Tabs.Any(t => PageAddress.IsSame(t.Url, page.Url));

    /// <summary>For windows that made way for others.</summary>
    public IReadOnlyList<WindowMatch> Await(IReadOnlyList<SavedWindow> wanted) =>
        Wait([.. wanted.GroupBy(w => w.AppId, StringComparer.OrdinalIgnoreCase).Select(g => g.ToList())], (program, windows) => windows.Count >= program.Count);

    private List<WindowMatch> Wait(List<List<SavedWindow>> programs, Func<List<SavedWindow>, List<DesktopWindow>, bool> isComplete)
    {
        while (true)
        {
            var now = desktop.Read().Windows.Where(w => !known.Contains(w.Key)).ToList();
            foreach (var window in now) firstSeen.TryAdd(window.Key, clock.ElapsedMilliseconds);
            var isOver = clock.Elapsed >= patience.Limit || !desktop.IsUsable;
            var fresh = programs.Select(p => now.Where(w =>
                string.Equals(w.AppId, p[0].AppId, StringComparison.OrdinalIgnoreCase)
                && (isOver || clock.ElapsedMilliseconds - firstSeen[w.Key] >= patience.Steady.TotalMilliseconds)).ToList()).ToList();
            // Everyone is asked, because the next window may have to be opened.
            if (isOver || programs.Zip(fresh).Count(p => isComplete(p.First, p.Second)) == programs.Count)
                return [.. programs.Zip(fresh).SelectMany(p => Assign(p.First, p.Second))];
            Thread.Sleep(patience.Pause);
        }
    }

    /// <summary>Which of the new windows takes which place. The same project or page first, then the best fitting title.</summary>
    private IEnumerable<WindowMatch> Assign(List<SavedWindow> wanted, List<DesktopWindow> windows)
    {
        var pairs = wanted.SelectMany(s => windows.Select(w => (Saved: s, Window: w)))
            .OrderByDescending(p => ShowsProjectOf(p.Saved, p.Window) || ShowsPageOf(p.Saved, p.Window))
            .ThenByDescending(p => WindowTitle.Similarity(p.Window.Label, p.Saved.Label)).ToList();
        var settled = new HashSet<Guid>();
        foreach (var (saved, window) in pairs)
        {
            if (settled.Contains(saved.Id) || known.Contains(window.Key)) continue;
            settled.Add(saved.Id);
            known.Add(window.Key);
            yield return new(saved, MatchKind.Found, window, []);
        }
    }
}

using System.Diagnostics;

namespace PersonalOS.Companion.Core;

/// <summary>How long opened programs may take. Whoever asked from the iPhone waits 45 seconds at most.</summary>
public sealed record Patience
{
    public TimeSpan Limit { get; init; } = TimeSpan.FromSeconds(25);
    /// <summary>How long a new window has to stay before it counts.</summary>
    public TimeSpan Steady { get; init; } = TimeSpan.FromMilliseconds(700);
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
        var programs = wanted.GroupBy(w => w.AppId, StringComparer.OrdinalIgnoreCase).Select(g => g.ToList()).ToList();
        var opened = programs.ToDictionary(p => p, p => desktop.Open(p[0]) ? 1 : 0);
        return Wait([.. programs.Where(p => opened[p] > 0)], (program, windows) =>
        {
            if (windows < opened[program] || opened[program] >= program.Count) return;
            opened[program]++;
            desktop.Open(program[opened[program] - 1]);
        });
    }

    /// <summary>For windows that made way for others.</summary>
    public IReadOnlyList<WindowMatch> Await(IReadOnlyList<SavedWindow> wanted) =>
        Wait([.. wanted.GroupBy(w => w.AppId, StringComparer.OrdinalIgnoreCase).Select(g => g.ToList())], (_, _) => { });

    private List<WindowMatch> Wait(List<List<SavedWindow>> programs, Action<List<SavedWindow>, int> onProgress)
    {
        while (true)
        {
            var now = desktop.Read().Windows.Where(w => !known.Contains(w.Key)).ToList();
            foreach (var window in now) firstSeen.TryAdd(window.Key, clock.ElapsedMilliseconds);
            var isOver = clock.Elapsed >= patience.Limit || !desktop.IsUsable;
            var fresh = programs.Select(p => now.Where(w =>
                string.Equals(w.AppId, p[0].AppId, StringComparison.OrdinalIgnoreCase)
                && (isOver || clock.ElapsedMilliseconds - firstSeen[w.Key] >= patience.Steady.TotalMilliseconds)).ToList()).ToList();
            if (isOver || programs.Zip(fresh).All(p => p.Second.Count >= p.First.Count))
                return [.. programs.Zip(fresh).SelectMany(p => Assign(p.First, p.Second))];
            foreach (var (program, windows) in programs.Zip(fresh)) onProgress(program, windows.Count);
            Thread.Sleep(patience.Pause);
        }
    }

    /// <summary>Which of the new windows takes which place. The best fitting title first, all others are equal.</summary>
    private IEnumerable<WindowMatch> Assign(List<SavedWindow> wanted, List<DesktopWindow> windows)
    {
        var pairs = wanted.SelectMany(s => windows.Select(w => (Saved: s, Window: w)))
            .OrderByDescending(p => WindowTitle.Similarity(p.Window.Label, p.Saved.Label)).ToList();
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

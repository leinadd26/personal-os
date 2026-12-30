namespace PersonalOS.Companion.Core;

public enum MatchKind
{
    Found,
    /// <summary>Several windows could be meant. Somebody has to choose.</summary>
    Unsure,
    Missing,
}

/// <summary>Which open window stands for a saved one.</summary>
/// <param name="Window">The choice, or the suggestion if unsure.</param>
/// <param name="Candidates">Other windows of the same program that are still free, best first.</param>
public sealed record WindowMatch(SavedWindow Saved, MatchKind Kind, DesktopWindow? Window, IReadOnlyList<DesktopWindow> Candidates);

public static class Matching
{
    /// <summary>
    /// Certain is only: chosen by hand, the very same window, the only one with that title, or the only one left
    /// of its program. Everything else is a question, never a guess.
    /// </summary>
    /// <param name="shows">Whether a window shows the saved project or tabs. Null if nobody knows.</param>
    public static IReadOnlyList<WindowMatch> Match(
        IReadOnlyList<SavedWindow> saved, IReadOnlyList<DesktopWindow> open, IReadOnlyDictionary<Guid, WindowKey>? chosen = null,
        Func<SavedWindow, DesktopWindow, bool?>? shows = null)
    {
        var found = new Dictionary<Guid, DesktopWindow>();
        var taken = new HashSet<WindowKey>();
        void Take(SavedWindow window, DesktopWindow match)
        {
            found[window.Id] = match;
            taken.Add(match.Key);
        }

        foreach (var window in saved)
            if (chosen?.GetValueOrDefault(window.Id) is { } key && open.FirstOrDefault(w => w.Key == key) is { } match && !taken.Contains(key))
                Take(window, match);

        foreach (var window in saved.Where(w => !found.ContainsKey(w.Id)))
            if (open.FirstOrDefault(w => w.Key == window.LastSeen && SameApp(window, w) && shows?.Invoke(window, w) != false) is { } match && !taken.Contains(match.Key))
                Take(window, match);

        foreach (var window in saved.Where(w => !found.ContainsKey(w.Id)))
            if (Free(window).FirstOrDefault(w => shows?.Invoke(window, w) == true) is { } match) Take(window, match);

        foreach (var app in saved.Where(w => !found.ContainsKey(w.Id)).GroupBy(w => w.AppId).ToList())
        {
            var titles = app.ToList();
            foreach (var window in titles)
            {
                var same = Free(window).Where(w => SameTitle(w, window)).ToList();
                if (same.Count == 1 && titles.Count(t => string.Equals(t.Label, window.Label, StringComparison.OrdinalIgnoreCase)) == 1) Take(window, same[0]);
            }
            var left = titles.Where(w => !found.ContainsKey(w.Id)).ToList();
            if (left.Count == 1 && Free(left[0]) is { Count: 1 } last) Take(left[0], last[0]);
        }

        // Suggestions don't take the same window twice.
        var suggested = new HashSet<WindowKey>();
        return [.. saved.Select(window =>
        {
            if (found.TryGetValue(window.Id, out var match)) return new WindowMatch(window, MatchKind.Found, match, Free(window));
            var free = Free(window);
            if (free.Count == 0) return new WindowMatch(window, MatchKind.Missing, null, []);
            var suggestion = free.FirstOrDefault(w => !suggested.Contains(w.Key));
            if (suggestion is not null) suggested.Add(suggestion.Key);
            return new WindowMatch(window, suggestion is null ? MatchKind.Missing : MatchKind.Unsure, suggestion, free);
        })];

        List<DesktopWindow> Free(SavedWindow window) =>
            [.. open.Where(w => SameApp(window, w) && !taken.Contains(w.Key) && shows?.Invoke(window, w) != false).OrderByDescending(w => WindowTitle.Similarity(w.Label, window.Label))];
    }

    private static bool SameApp(SavedWindow saved, DesktopWindow window) => string.Equals(saved.AppId, window.AppId, StringComparison.OrdinalIgnoreCase);

    private static bool SameTitle(DesktopWindow window, SavedWindow saved) => string.Equals(window.Label, saved.Label, StringComparison.OrdinalIgnoreCase);
}

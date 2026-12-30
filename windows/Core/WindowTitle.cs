namespace PersonalOS.Companion.Core;

public static class WindowTitle
{
    private static readonly string[] Separators = [" - ", " – ", " — ", " | "];

    public static string WithoutApp(string title, string app)
    {
        var text = new string([.. title.Where(c => !char.IsControl(c) && c is not ('\u200b' or '\u200e' or '\u200f' or '\ufeff'))]).Trim();
        if (string.Equals(text, app, StringComparison.OrdinalIgnoreCase)) return "";
        foreach (var separator in Separators)
        {
            var cut = text.LastIndexOf(separator, StringComparison.Ordinal);
            if (cut <= 0) continue;
            var end = text[(cut + separator.Length)..].Trim();
            // "Google Chrome" for "Chrome", "Microsoft Edge" for "Edge" and the other way round.
            if (end.Length > 2 && (app.Contains(end, StringComparison.OrdinalIgnoreCase) || end.Contains(app, StringComparison.OrdinalIgnoreCase)))
                return text[..cut].Trim();
        }
        return text;
    }

    /// <summary>How much two titles have in common, from 0 to 1.</summary>
    public static double Similarity(string a, string b)
    {
        if (string.Equals(a, b, StringComparison.OrdinalIgnoreCase)) return 1;
        var left = Words(a);
        var right = Words(b);
        if (left.Count == 0 || right.Count == 0) return 0;
        return (double)left.Intersect(right).Count() / left.Union(right).Count();
    }

    private static HashSet<string> Words(string text) =>
        [.. new string([.. text.ToLowerInvariant().Select(c => char.IsLetterOrDigit(c) ? c : ' ')]).Split(' ', StringSplitOptions.RemoveEmptyEntries)];
}

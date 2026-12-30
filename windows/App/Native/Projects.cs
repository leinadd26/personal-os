using System.IO;
using System.Text.Json;

namespace PersonalOS.Companion.Native;

/// <summary>
/// The folders and workspaces Visual Studio Code knows, from its own notes. A window only shows the name in its
/// title, "main.ts - PersonalOS - Visual Studio Code".
/// </summary>
/// <param name="data">Its data folder. Only read.</param>
internal sealed class Projects(string data)
{
    public static Projects OfCode { get; } = new(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Code"));

    public static bool IsEditor(string appId) => appId.StartsWith("code.exe|", StringComparison.OrdinalIgnoreCase);

    /// <summary>The project named in a title. With several of the same name the one that is open, then the one used last.</summary>
    public string? Find(string title)
    {
        var known = Read();
        // The project stands behind the file, which may have the same name.
        foreach (var part in title.Split(" - ").Reverse().Select(p => p.Trim().TrimStart('●').Trim()))
        {
            var named = known.Where(p => Names(p, part)).ToList();
            if (named.Count == 0) continue;
            var open = named.Count == 1 ? "" : ReadOpen();
            return named.OrderByDescending(p => open.Contains(JsonEncodedText.Encode(p.Uri, System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping).ToString(), StringComparison.OrdinalIgnoreCase))
                .ThenByDescending(p => p.UsedAt).First().Uri;
        }
        return null;
    }

    /// <summary>The arguments that open it, or null if it is gone.</summary>
    /// <remarks>The address has to come last. The editor refuses to start if options follow it.</remarks>
    public static string[]? Arguments(string uri)
    {
        if (!Uri.TryCreate(uri, UriKind.Absolute, out var address)) return null;
        var isWorkspace = uri.EndsWith(".code-workspace", StringComparison.OrdinalIgnoreCase);
        if (address.IsFile && !(isWorkspace ? File.Exists(PathOf(address)) : Directory.Exists(PathOf(address)))) return null;
        return ["--new-window", isWorkspace ? "--file-uri" : "--folder-uri", uri];
    }

    // Visual Studio Code writes "file:///c%3A/…", which .NET doesn't take for a drive.
    private static string PathOf(Uri address) => address.IsUnc ? address.LocalPath : Uri.UnescapeDataString(address.AbsolutePath).TrimStart('/').Replace('/', '\\');

    private sealed record Project(string Uri, string Name, bool IsWorkspace, DateTime UsedAt);

    // "Karo (Arbeitsbereich)", in the language of the editor.
    private static bool Names(Project project, string part) => string.Equals(part, project.Name, StringComparison.OrdinalIgnoreCase)
        || project.IsWorkspace && part.EndsWith(')') && part.StartsWith(project.Name + " (", StringComparison.OrdinalIgnoreCase);

    private List<Project> Read()
    {
        var found = new List<Project>();
        try
        {
            foreach (var folder in Directory.EnumerateDirectories(Path.Combine(data, "User", "workspaceStorage")))
            {
                var file = Path.Combine(folder, "workspace.json");
                if (!File.Exists(file)) continue;
                try
                {
                    using var note = JsonDocument.Parse(File.ReadAllText(file));
                    var isWorkspace = note.RootElement.TryGetProperty("workspace", out var uri);
                    if (!isWorkspace && !note.RootElement.TryGetProperty("folder", out uri) || uri.GetString() is not { } text) continue;
                    var name = Uri.UnescapeDataString(text.TrimEnd('/').Split('/')[^1]);
                    if (isWorkspace) name = Path.GetFileNameWithoutExtension(name);
                    var state = Path.Combine(folder, "state.vscdb");
                    if (name != "") found.Add(new(text, name, isWorkspace, File.GetLastWriteTimeUtc(File.Exists(state) ? state : file)));
                }
                catch (Exception error) when (error is JsonException or InvalidOperationException or IOException or UnauthorizedAccessException) { }
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
        return found;
    }

    /// <summary>Visual Studio Code lists here what is open, for its backups.</summary>
    private string ReadOpen()
    {
        try
        {
            using var note = JsonDocument.Parse(File.ReadAllText(Path.Combine(data, "User", "globalStorage", "storage.json")));
            return note.RootElement.TryGetProperty("backupWorkspaces", out var open) ? open.GetRawText() : "";
        }
        catch (Exception error) when (error is JsonException or InvalidOperationException or IOException or UnauthorizedAccessException) { return ""; }
    }
}

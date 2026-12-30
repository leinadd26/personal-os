using System.Text.Json;
using System.Text.Json.Serialization;

using PersonalOS.Companion.Core.Cloud;

namespace PersonalOS.Companion.Core;

/// <summary>Workspaces, the running session and what belongs to the connection, in files on this PC.</summary>
public sealed class Store(string folder)
{
    private const int Version = 1;
    private static readonly JsonSerializerOptions Options = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Converters = { new JsonStringEnumConverter() },
        RespectNullableAnnotations = true,
        RespectRequiredConstructorParameters = true,
    };

    private sealed record WorkspaceFile(int Version, IReadOnlyList<Workspace> Workspaces);
    private sealed record SessionFile(int Version, Session Session);
    private sealed record ConnectionDocument(int Version, ConnectionFile Connection);

    private string WorkspacesPath => Path.Combine(folder, "workspaces.json");
    private string SessionPath => Path.Combine(folder, "session.json");
    private string ConnectionPath => Path.Combine(folder, "connection.json");

    public IReadOnlyList<Workspace> LoadWorkspaces() => Load<WorkspaceFile>(WorkspacesPath)?.Workspaces ?? [];
    public void SaveWorkspaces(IReadOnlyList<Workspace> workspaces) => Save(WorkspacesPath, new WorkspaceFile(Version, workspaces));
    public Session? LoadSession() => Load<SessionFile>(SessionPath)?.Session;

    public void SaveSession(Session? session)
    {
        if (session is null) File.Delete(SessionPath);
        else Save(SessionPath, new SessionFile(Version, session));
    }

    public ConnectionFile? LoadConnection() => Load<ConnectionDocument>(ConnectionPath)?.Connection;
    public void SaveConnection(ConnectionFile connection) => Save(ConnectionPath, new ConnectionDocument(Version, connection));

    private static T? Load<T>(string path) where T : class
    {
        if (!File.Exists(path)) return null;
        try
        {
            using var file = File.OpenRead(path);
            using var document = JsonDocument.Parse(file);
            if (document.RootElement.GetProperty("version").GetInt32() == Version) return document.Deserialize<T>(Options);
        }
        catch (Exception error) when (error is JsonException or InvalidOperationException or KeyNotFoundException or FormatException) { }
        // Unreadable or from a newer version: put it aside, never overwrite it.
        File.Move(path, $"{path}.{DateTime.Now:yyyyMMdd-HHmmss-fff}.unlesbar", overwrite: true);
        return null;
    }

    private void Save<T>(string path, T content)
    {
        Directory.CreateDirectory(folder);
        // Written beside and then exchanged, so that a power cut leaves the old or the new file.
        var draft = path + ".neu";
        using (var file = File.Create(draft))
        {
            JsonSerializer.Serialize(file, content, Options);
            file.Flush(flushToDisk: true);
        }
        File.Move(draft, path, overwrite: true);
    }
}

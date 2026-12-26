import Foundation

/// Everything the library holds. Plans and templates point to activities and workspaces by ID,
/// so renaming or archiving one never breaks a link.
struct Library: Codable, Hashable, Sendable {
    var version = 1
    var activities: [LibraryActivity]
    var workspaces: [LibraryWorkspace]
    var templates: [DayTemplate]
    /// The template being edited. Stored too, because the system may end the app in the background.
    var draft: TemplateDraft?
}

struct LibraryActivity: Identifiable, Codable, Hashable, Sendable {
    var activity: Activity
    let kind: BlockKind
    var isArchived = false

    var id: String { activity.id }
}

struct LibraryWorkspace: Identifiable, Codable, Hashable, Sendable {
    var workspace: Workspace
    /// Set up on the PC later; the iPad only shows it.
    let setup: WorkspaceSetup
    var isArchived = false

    var id: String { workspace.id }
}

struct TemplateDraft: Codable, Hashable, Sendable {
    let templateID: String
    var items: [PlanItem]
}

/// Keeps the library in one file on the device.
struct LibraryArchive: LibraryStorage {
    /// `nil` keeps nothing, for previews and tests.
    let folder: URL?

    static let device = LibraryArchive(folder: URL.applicationSupportDirectory.appending(path: "Library"))
    static let none = LibraryArchive(folder: nil)

    private var file: URL? { folder?.appending(path: "library.json") }

    /// `nil` if nothing has been stored yet.
    func load() -> Library? {
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return nil }
        if let data = try? Data(contentsOf: file), let library = try? JSONDecoder().decode(Library.self, from: data) {
            return library
        }
        // Put aside instead of being overwritten by the next change. Never replaces an earlier one.
        let aside = file.appendingPathExtension("damaged-\(UUID().uuidString)")
        try? FileManager.default.moveItem(at: file, to: aside)
        return nil
    }

    func save(_ library: Library) throws {
        guard let folder, let file else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(library).write(to: file, options: .atomic)
    }
}

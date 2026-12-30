import Foundation

/// The invented arrangement of the examples. Kept in stored libraries, but no longer shown: what a
/// workspace looks like comes from the PC, see `PCLayout`.
struct WorkspaceSetup: Codable, Hashable, Sendable {
    let computer: String
    let monitors: [WorkspaceMonitor]
    let startItems: [StartItem]

    var windowCount: Int { monitors.reduce(0) { $0 + $1.windows.count } }
}

struct WorkspaceMonitor: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let windows: [WorkspaceWindow]
}

/// Position and size are fractions of the monitor.
struct WorkspaceWindow: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let content: ContentKind
    var x = 0.0
    var y = 0.0
    var width = 1.0
    var height = 1.0
}

/// Something concrete, such as a course or a project, and the app that opens it.
struct StartItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let app: String
    let content: ContentKind
    /// Address or path.
    let location: String
}

enum ContentKind: String, Codable, Hashable, Sendable {
    case web
    case project
    case document
    case terminal
}

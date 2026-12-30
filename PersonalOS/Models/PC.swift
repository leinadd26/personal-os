import Foundation

/// The real window arrangement of a workspace, as the PC has saved it. Only monitors, places and the
/// names of programs: titles, paths and addresses never leave the PC.
struct PCLayout: Codable, Hashable, Sendable {
    /// Places and sizes are fractions of the width of the whole desk.
    struct Monitor: Codable, Hashable, Sendable {
        let name: String
        let isMain: Bool
        let x, y, width, height: Double
        /// From back to front.
        let windows: [Window]
    }

    /// Fractions of the monitor.
    struct Window: Codable, Hashable, Sendable {
        let app: String
        let x, y, width, height: Double
    }

    let monitors: [Monitor]

    var windowCount: Int { monitors.reduce(0) { $0 + $1.windows.count } }

    var summary: String {
        "\(monitors.count) \(monitors.count == 1 ? "Monitor" : "Monitore") · \(windowCount) Fenster"
    }

    /// As on the desk: rows from top to bottom, each from left to right.
    var rows: [[Monitor]] {
        var rows: [[Monitor]] = []
        for monitor in monitors.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) }) {
            // Beside each other if at least half of the lower one is level with the other.
            if let index = rows.firstIndex(where: { row in
                row.contains { min($0.y + $0.height, monitor.y + monitor.height) - max($0.y, monitor.y) >= min($0.height, monitor.height) / 2 }
            }) { rows[index].append(monitor) } else { rows.append([monitor]) }
        }
        return rows.map { $0.sorted { $0.x < $1.x } }
    }
}

struct PCPreview: Codable, Hashable, Sendable {
    /// The ID in the library.
    let workspace: String
    let revision: Int
    let layout: PCLayout
}

/// A PC as the server knows it.
struct PC: Codable, Hashable, Identifiable, Sendable {
    enum State: String, Codable, Sendable { case ready, locked, offline }

    let id: UUID
    let name: String
    let state: State
    /// Seconds since its last sign of life, by the server's clock.
    let age: Double
    /// The active workspace. `nil` beside a session if that one is not shared.
    let workspace: String?
    let session: UUID?
    let isChanged: Bool
    let canRestore: Bool
    let previews: [PCPreview]

    func preview(of workspace: String) -> PCPreview? { previews.first { $0.workspace == workspace } }
}

struct PCOverview: Codable, Hashable, Sendable {
    /// The server's time in seconds.
    let now: Double
    /// How long a sign of life counts.
    let fresh: Double
    let pcs: [PC]
}

/// The only four things a PC can be asked for.
enum PCAction: String, Codable, Sendable {
    case start
    case change = "switch"
    case restore = "end_restore"
    case keep = "end_keep"
}

struct PCRequest: Encodable, Hashable, Sendable {
    let id: UUID
    let pc: UUID
    let action: PCAction
    var workspace: String?
    var revision: Int?
    /// What was active when it was asked. If that is no longer true, nothing happens.
    var session: UUID?
    /// The server's time of the tap. Whatever gets stuck on the way is not carried out any more.
    let askedAt: Double

    enum CodingKeys: String, CodingKey {
        case id = "p_request", pc = "p_device", action = "p_kind", workspace = "p_workspace", revision = "p_revision", session = "p_session", askedAt = "p_asked_at"
    }

    /// Also names what is empty. The server finds its function by the names of all values.
    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(pc, forKey: .pc)
        try values.encode(action, forKey: .action)
        try values.encode(workspace, forKey: .workspace)
        try values.encode(revision, forKey: .revision)
        try values.encode(session, forKey: .session)
        try values.encode(askedAt, forKey: .askedAt)
    }
}

/// What has become of a request.
struct PCResult: Codable, Hashable, Sendable {
    let status: String
    var reason: String?
    var arranged: Int?
    var total: Int?

    var isFinal: Bool { status != "open" && status != "claimed" }
}

/// The seam to the PCs. They are never spoken to directly, only through the server.
protocol PCBackend: Sendable {
    func pcOverview() async throws -> PCOverview
    func ask(_ request: PCRequest) async throws -> PCResult
    /// `nil` if the request has never arrived.
    func result(of request: UUID) async throws -> PCResult?
    /// Only a reason to read again. Runs until its task is cancelled.
    func pcEvents() -> AsyncStream<Void>
}

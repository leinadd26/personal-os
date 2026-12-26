import Foundation

/// The two kinds of activity a day can contain.
enum BlockKind: String, Codable, Hashable, Sendable, CaseIterable {
    case productive
    case sport

    /// Sport is measured later with a stopwatch, so it never carries a planned duration.
    var hasPlannedDuration: Bool { self == .productive }
}

/// A deliberately broad activity ("Lernen"), never a concrete task.
struct Activity: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    let symbol: String
}

struct Workspace: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    let symbol: String
}

/// Focus presets offered for productive blocks.
enum FocusPreset: Int, CaseIterable, Identifiable, Sendable {
    case quick = 25
    case standard = 45
    case extended = 60
    case deep = 90

    static let `default` = FocusPreset.extended

    var id: Int { rawValue }
    var minutes: Int { rawValue }

    var title: String {
        switch self {
        case .quick: "Quick Focus"
        case .standard: "Standard Focus"
        case .extended: "Extended Focus"
        case .deep: "Deep Work"
        }
    }
}

enum PauseLength {
    static let `default` = 20
    static let options = [5, 10, 15, 20, 30, 45, 60]
}

struct ActivityBlock: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let kind: BlockKind
    /// Linked by ID. The copy kept here is what the library knew when it was chosen.
    var activity: Activity?
    var workspace: Workspace?
    /// `nil` for sport.
    var durationMinutes: Int?
    /// Length of the pause that follows this block *if* another block follows in the same phase.
    /// Whether a pause exists at all is derived by `DayPlan.rows(showsSlots:)`.
    var pauseAfterMinutes: Int

    init(
        id: UUID = UUID(),
        kind: BlockKind,
        activity: Activity? = nil,
        workspace: Workspace? = nil,
        durationMinutes: Int? = nil,
        pauseAfterMinutes: Int = PauseLength.default
    ) {
        self.id = id
        self.kind = kind
        self.activity = activity
        self.workspace = workspace
        self.durationMinutes = kind.hasPlannedDuration
            ? (durationMinutes ?? FocusPreset.default.minutes)
            : nil
        self.pauseAfterMinutes = pauseAfterMinutes
    }

    /// Same properties, new identity.
    func duplicated() -> ActivityBlock {
        ActivityBlock(
            kind: kind,
            activity: activity,
            workspace: workspace,
            durationMinutes: durationMinutes,
            pauseAfterMinutes: pauseAfterMinutes
        )
    }
}

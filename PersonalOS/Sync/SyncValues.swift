import Foundation

/// What a payload means. The version belongs to the format, not to the content.
protocol SyncValue: Codable, Equatable, Sendable {
    static var currentVersion: Int { get }
    var version: Int { get }
    /// Whether two values say the same to the user.
    func isSame(as other: Self) -> Bool
    /// Puts two changes to the same row together. `nil` if only the user can decide.
    /// - Parameter base: what both sides agreed on last, if they ever did.
    static func merged(base: Self?, local: Self, remote: Self) -> Self?
}

extension SyncValue {
    static var currentVersion: Int { 1 }
    func isSame(as other: Self) -> Bool { self == other }
    static func merged(base: Self?, local: Self, remote: Self) -> Self? { nil }

    /// `nil` if a newer app has written it, or if it is damaged.
    static func read(_ payload: Data) -> Self? {
        guard let format = try? JSONDecoder().decode(SyncFormat.self, from: payload), format.version <= currentVersion else { return nil }
        return try? JSONDecoder().decode(Self.self, from: payload)
    }
}

private struct SyncFormat: Decodable { let version: Int }

/// A confirmed plan. Drafts never leave the device.
struct PlanValue: SyncValue {
    var version = Self.currentVersion
    let plan: DayPlan
}

struct RunValue: SyncValue {
    var version = Self.currentVersion
    let run: DayRun
}

struct ActivityValue: SyncValue {
    var version = Self.currentVersion
    /// Only a hint for where a new entry belongs in a list.
    let position: Int
    let entry: LibraryActivity

    func isSame(as other: ActivityValue) -> Bool { entry == other.entry }
}

/// Name, symbol and archive. The window arrangement is still an example and stays on the device.
struct WorkspaceValue: SyncValue {
    var version = Self.currentVersion
    let position: Int
    let workspace: Workspace
    let isArchived: Bool

    func isSame(as other: WorkspaceValue) -> Bool { workspace == other.workspace && isArchived == other.isArchived }
}

struct TemplateValue: SyncValue {
    var version = Self.currentVersion
    let position: Int
    let template: DayTemplate

    func isSame(as other: TemplateValue) -> Bool { template == other.template }
}

struct DeviceValue: SyncValue {
    enum Kind: String, Codable, Sendable {
        case iPad
        case iPhone
    }

    var version = Self.currentVersion
    let name: String
    let kind: Kind
    /// When the device last synchronised, by its own clock.
    var seenAt: Date
}

// MARK: - The library's first contents

/// Every device starts with the same examples. They only travel once the user has changed them.
extension LibraryActivity {
    var isUntouchedSample: Bool { SampleCatalog.library.activities.contains(self) }
}

extension WorkspaceValue {
    var isUntouchedSample: Bool {
        SampleCatalog.library.workspaces.contains { $0.workspace == workspace && $0.isArchived == isArchived }
    }
}

extension DayTemplate {
    /// Compares contents, because every device gave the blocks identities of its own.
    var isUntouchedSample: Bool {
        guard let sample = SampleCatalog.library.templates.first(where: { $0.id == id }) else { return false }
        return name == sample.name && isArchived == sample.isArchived && items.map(\.content) == sample.items.map(\.content)
    }
}

private extension PlanItem {
    var content: [String] {
        switch self {
        case .anchor(let anchor): ["anchor", anchor.name, anchor.symbol, anchor.start?.id ?? ""]
        case .block(let block):
            [block.kind.rawValue, block.activity?.id ?? "", block.workspace?.id ?? "", "\(block.durationMinutes ?? 0)", "\(block.pauseAfterMinutes)", "\(block.forecastMinutes)"]
        }
    }
}

import Foundation

/// A change that was made on two sides and cannot be merged. Both versions are kept until the user decides.
struct SyncConflict: Identifiable, Hashable, Sendable {
    let table: SyncTable
    let key: String

    var id: String { "\(table.rawValue)/\(key)" }
}

/// One table, seen from this device.
@MainActor
protocol SyncLaneProtocol: AnyObject {
    var table: SyncTable { get }
    var pendingCount: Int { get }
    var conflicts: [SyncConflict] { get }
    /// Written by a newer app, so this one leaves it alone.
    var hasUnreadable: Bool { get }

    func pull(from backend: any SyncBackend) async throws
    /// - Returns: whether something has changed on the server meanwhile, so that it has to be read again.
    func push(to backend: any SyncBackend) async throws -> Bool
    func knows(_ key: String, revision: Int) -> Bool
    func resolve(_ key: String, keepingLocal: Bool) throws
}

/// Compares the local values with what the server had last. The difference is what still has to be
/// sent. So nothing is queued, and nothing is lost if the app ends at any point.
@MainActor
final class SyncLane<Value: SyncValue>: SyncLaneProtocol {
    /// What is remembered between two launches.
    private struct State: Codable {
        struct Base: Codable {
            var revision: Int
            var value: Value
        }

        /// The version both sides agreed on last.
        var bases: [String: Base] = [:]
        /// Written, but not confirmed yet. If the answer got lost, this recognises the own change.
        var sent: [String: Value] = [:]
        /// The server's version of an open conflict.
        var conflicts: [String: Base] = [:]
    }

    let table: SyncTable
    private let file: URL?
    /// Which rows this device may write.
    private let isAuthor: @MainActor (String) -> Bool
    private let isSample: @MainActor (Value) -> Bool
    private let values: @MainActor () -> [String: Value]
    private let onReceive: @MainActor (String, Value) throws -> Void

    private var state: State
    /// As read in this launch.
    private var revisions: [String: Int] = [:]
    private var unreadable: Set<String> = []

    init(
        _ table: SyncTable,
        folder: URL?,
        isAuthor: @escaping @MainActor (String) -> Bool,
        isSample: @escaping @MainActor (Value) -> Bool = { _ in false },
        values: @escaping @MainActor () -> [String: Value],
        onReceive: @escaping @MainActor (String, Value) throws -> Void
    ) {
        self.table = table
        self.isAuthor = isAuthor
        self.isSample = isSample
        self.values = values
        self.onReceive = onReceive
        file = folder?.appending(path: "\(table.rawValue).json")
        state = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    /// The server's last known values, for tables that have no other place on the device.
    var known: [String: Value] { state.bases.mapValues(\.value) }

    // MARK: What is open

    var pendingCount: Int { pendingKeys(values()).count }
    var conflicts: [SyncConflict] { state.conflicts.keys.sorted().map { SyncConflict(table: table, key: $0) } }
    var hasUnreadable: Bool { !unreadable.isEmpty }

    private func pendingKeys(_ values: [String: Value]) -> [String] {
        values.filter { key, value in
            guard isAuthor(key), state.conflicts[key] == nil, !unreadable.contains(key) else { return false }
            guard let base = state.bases[key] else { return !isSample(value) }
            return !value.isSame(as: base.value)
        }
        .keys.sorted()
    }

    func knows(_ key: String, revision: Int) -> Bool {
        state.bases[key].map { $0.revision >= revision } ?? false
    }

    // MARK: Reading

    func pull(from backend: any SyncBackend) async throws {
        let current = try await backend.revisions(in: table)
        revisions = current
        let changed = current.filter { state.bases[$0.key]?.revision != $0.value }.keys.sorted()
        guard !changed.isEmpty else { return }
        var received: [(SyncRecord, Value)] = []
        for record in try await backend.records(in: table, keys: changed) {
            revisions[record.key] = record.revision
            if let value = Value.read(record.payload) {
                unreadable.remove(record.key)
                received.append((record, value))
            } else {
                unreadable.insert(record.key)
            }
        }
        // In the order in which entries belong into a list.
        for (record, value) in received.sorted(by: { position($0.1) < position($1.1) }) {
            try receive(value, record)
        }
    }

    private func position(_ value: Value) -> Int {
        switch value {
        case let value as ActivityValue: value.position
        case let value as WorkspaceValue: value.position
        case let value as TemplateValue: value.position
        default: 0
        }
    }

    private func receive(_ value: Value, _ record: SyncRecord) throws {
        let key = record.key, local = values()[key], base = state.bases[key]
        let new = State.Base(revision: record.revision, value: value)
        // The own change arrived, only the answer got lost.
        let isOurs = state.sent[key].map(value.isSame) ?? false
        let isEqual = local.map(value.isSame) ?? false

        guard isOurs || isEqual || local == nil || !isAuthor(key)
            || base.map({ $0.value.isSame(as: local!) }) ?? isSample(local!)
        else {
            if let merged = Value.merged(base: base?.value, local: local!, remote: value) {
                // What the server doesn't have of it yet is sent next.
                if !merged.isSame(as: local!) { try onReceive(key, merged) }
                return try settle(key, new)
            }
            state.conflicts[key] = new
            return try save()
        }
        // Nothing is ever deleted here because it is gone elsewhere.
        if !isOurs, !isEqual, !record.isDeleted { try onReceive(key, value) }
        try settle(key, new)
    }

    /// Both sides agree on a version.
    private func settle(_ key: String, _ base: State.Base) throws {
        state.bases[key] = base
        state.sent[key] = nil
        state.conflicts[key] = nil
        try save()
    }

    // MARK: Writing

    func push(to backend: any SyncBackend) async throws -> Bool {
        var isStale = false
        let missing = values().filter { state.bases[$0.key] != nil && revisions[$0.key] == nil && isAuthor($0.key) }.keys
        for key in Set(pendingKeys(values())).union(missing).sorted() {
            // It may have changed while the previous one was on its way.
            guard let value = values()[key] else { continue }
            let revision = revisions[key]
            guard revision == nil || revision == state.bases[key]?.revision else {
                isStale = true
                continue
            }
            // Remembered before it is sent, otherwise a lost answer would look like a foreign change.
            state.sent[key] = value
            try save()
            if let new = try await backend.write(try JSONEncoder().encode(value), to: key, in: table, after: revision) {
                revisions[key] = new
                try settle(key, State.Base(revision: new, value: value))
            } else {
                isStale = true
            }
        }
        return isStale
    }

    // MARK: Conflicts

    func resolve(_ key: String, keepingLocal: Bool) throws {
        guard let conflict = state.conflicts[key] else { return }
        if !keepingLocal { try onReceive(key, conflict.value) }
        // Kept local values now differ from the agreed version, so they are sent next.
        try settle(key, conflict)
    }

    private func save() throws {
        guard let file else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

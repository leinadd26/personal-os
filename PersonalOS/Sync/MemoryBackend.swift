#if DEBUG
import Foundation

/// A server in memory that follows the same rules as the real one: one revision at a time, and no
/// blind overwriting. For tests and previews; nothing of it is part of the released app.
final class MemoryServer: @unchecked Sendable {
    private let lock = NSLock()
    private var tables: [SyncTable: [String: SyncRecord]] = [:]
    /// Like a server that hasn't been extended yet.
    private var missing: Set<SyncTable> = []
    private var listeners: [UUID: (device: String, AsyncStream<SyncEvent>.Continuation)] = [:]

    func records(in table: SyncTable) -> [String: SyncRecord] { lock.withLock { tables[table] ?? [:] } }

    var missingTables: Set<SyncTable> {
        get { lock.withLock { missing } }
        set { lock.withLock { missing = newValue } }
    }

    func write(_ payload: Data, to key: String, in table: SyncTable, after revision: Int?) -> Int? {
        lock.withLock {
            guard tables[table]?[key]?.revision == revision else { return nil }
            let new = (revision ?? 0) + 1
            tables[table, default: [:]][key] = SyncRecord(key: key, payload: payload, revision: new)
            listeners.values.forEach { $0.1.yield(.changed(table, key: key, revision: new)) }
            return new
        }
    }

    fileprivate func listen(_ device: String, _ continuation: AsyncStream<SyncEvent>.Continuation) -> UUID {
        lock.withLock {
            let id = UUID()
            listeners[id] = (device, continuation)
            continuation.yield(.reachable(true))
            continuation.yield(.listening)
            tellPresence()
            return id
        }
    }

    fileprivate func leave(_ id: UUID) {
        lock.withLock {
            listeners[id] = nil
            tellPresence()
        }
    }

    private func tellPresence() {
        let present = Set(listeners.values.map(\.device))
        listeners.values.forEach { $0.1.yield(.present(present)) }
    }
}

/// One device's connection to a `MemoryServer`, with everything that can go wrong on the way.
final class MemoryBackend: SyncBackend, @unchecked Sendable {
    enum Failure {
        case offline
        /// The next change arrives, but its answer gets lost.
        case lostAnswer
        case expired
    }

    static let account = SyncAccount(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, email: "test@example.com")
    static let password = "test"

    let server: MemoryServer
    private let lock = NSLock()
    private var isSignedIn: Bool
    private var nextFailure: Failure?
    private var writes = 0
    private let reportsEvents: Bool

    init(server: MemoryServer = MemoryServer(), isSignedIn: Bool = true, failure: Failure? = nil, reportsEvents: Bool = false) {
        self.server = server
        self.isSignedIn = isSignedIn
        self.reportsEvents = reportsEvents
        nextFailure = failure
    }

    var failure: Failure? {
        get { lock.withLock { nextFailure } }
        set { lock.withLock { nextFailure = newValue } }
    }

    var writeCount: Int { lock.withLock { writes } }

    func storedAccount() async -> SyncAccount? { lock.withLock { isSignedIn ? Self.account : nil } }

    func signIn(email: String, password: String) async throws -> SyncAccount {
        if failure == .offline { throw SyncError.offline }
        guard email == Self.account.email, password == Self.password else { throw SyncError.wrongCredentials }
        lock.withLock { isSignedIn = true }
        return Self.account
    }

    func signOut() async { lock.withLock { isSignedIn = false } }

    func validate() async throws {
        switch failure {
        case .offline: throw SyncError.offline
        case .expired: throw SyncError.signedOut
        case .lostAnswer, nil: break
        }
    }

    func revisions(in table: SyncTable) async throws -> [String: Int] {
        try await validate()
        if server.missingTables.contains(table) { throw SyncError.missingTable }
        return server.records(in: table).mapValues(\.revision)
    }

    func records(in table: SyncTable, keys: [String]) async throws -> [SyncRecord] {
        try await validate()
        return keys.compactMap { server.records(in: table)[$0] }
    }

    func write(_ payload: Data, to key: String, in table: SyncTable, after revision: Int?) async throws -> Int? {
        try await validate()
        lock.withLock { writes += 1 }
        let new = server.write(payload, to: key, in: table, after: revision)
        if failure == .lostAnswer {
            failure = nil
            throw SyncError.offline
        }
        return new
    }

    func events(for account: SyncAccount, device: String) -> AsyncStream<SyncEvent> {
        AsyncStream { continuation in
            guard reportsEvents else { return }
            let id = server.listen(device, continuation)
            continuation.onTermination = { [server] _ in server.leave(id) }
        }
    }
}
#endif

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
    let pc: MemoryPC?

    init(server: MemoryServer = MemoryServer(), isSignedIn: Bool = true, failure: Failure? = nil, reportsEvents: Bool = false, pc: MemoryPC? = nil) {
        self.pc = pc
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

/// A PC in memory. It answers like the real one: only to what fits what is true there.
final class MemoryPC: @unchecked Sendable {
    enum Behaviour {
        case carriesOut
        /// One window is not open.
        case partial
        /// Takes the request and is never heard of again.
        case silent
        /// The server never hears of the request.
        case unreachable
        /// Carries it out, but the answer gets lost.
        case lostAnswer
    }

    static let id = UUID(uuidString: "00000000-0000-4000-8000-0000000000AA")!

    private let lock = NSLock()
    private var state: PC
    private var results: [UUID: PCResult] = [:]
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var asked: [PCRequest] = []
    private var isDown = false
    private let isMissing: Bool
    private let behaviour: Behaviour
    private let delay: Duration

    init(_ state: PC, behaviour: Behaviour = .carriesOut, delay: Duration = .milliseconds(900), isMissing: Bool = false) {
        (self.state, self.behaviour, self.delay, self.isMissing) = (state, behaviour, delay, isMissing)
    }

    var requests: [PCRequest] { lock.withLock { asked } }
    /// Whether this device can reach the server.
    var isUnreachable: Bool {
        get { lock.withLock { isDown } }
        set { lock.withLock { isDown = newValue } }
    }

    var pc: PC {
        get { lock.withLock { state } }
        set {
            lock.withLock { state = newValue }
            tell()
        }
    }

    private func tell() { lock.withLock { Array(listeners.values) }.forEach { $0.yield() } }

    fileprivate func overview() throws -> PCOverview {
        if isMissing { throw SyncError.missingTable }
        if isUnreachable { throw SyncError.offline }
        return PCOverview(now: Date.now.timeIntervalSince1970, fresh: 40, pcs: [pc])
    }

    fileprivate func ask(_ request: PCRequest) async throws -> PCResult {
        lock.withLock { asked.append(request) }
        if behaviour == .unreachable || isUnreachable { throw SyncError.offline }
        let now = pc
        var refusal: String?
        if now.state != .ready { refusal = now.state.rawValue }
        if now.session != request.session { refusal = "outdated" }
        if let workspace = request.workspace, now.preview(of: workspace)?.revision != request.revision { refusal = "outdated" }
        if let refusal { return PCResult(status: "refused", reason: refusal) }
        lock.withLock { results[request.id] = PCResult(status: "claimed") }
        if behaviour != .silent {
            Task { [self] in
                try? await Task.sleep(for: delay)
                carryOut(request)
            }
        }
        if behaviour == .lostAnswer { throw SyncError.offline }
        return PCResult(status: "open")
    }

    private func carryOut(_ request: PCRequest) {
        let old = pc
        let isStart = request.action == .start || request.action == .change
        let total = request.workspace.flatMap { old.preview(of: $0) }?.layout.windowCount ?? 2
        lock.withLock {
            results[request.id] = behaviour == .partial && isStart
                ? PCResult(status: "partial", arranged: total - 1, total: total)
                : PCResult(status: "done", arranged: total, total: total)
        }
        pc = PC(id: old.id, name: old.name, state: old.state, age: 0, workspace: isStart ? request.workspace : nil, session: isStart ? UUID() : nil, isChanged: false, canRestore: isStart, previews: old.previews)
    }

    fileprivate func result(of request: UUID) throws -> PCResult? {
        if isUnreachable { throw SyncError.offline }
        return lock.withLock { results[request] }
    }

    fileprivate func events() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            lock.withLock { listeners[id] = continuation }
            continuation.onTermination = { [weak self] _ in self?.lock.withLock { self?.listeners[id] = nil } }
        }
    }

    // MARK: Samples

    static func window(_ app: String, _ x: Double = 0, _ y: Double = 0, _ width: Double = 1, _ height: Double = 1) -> PCLayout.Window {
        PCLayout.Window(app: app, x: x, y: y, width: width, height: height)
    }

    private static func layout(_ left: [PCLayout.Window], _ main: [PCLayout.Window]) -> PCLayout {
        PCLayout(monitors: [
            .init(name: "Linker Monitor", isMain: false, x: 0, y: 0, width: 0.5, height: 0.3125, windows: left),
            .init(name: "Hauptmonitor", isMain: true, x: 0.5, y: 0, width: 0.5, height: 0.3125, windows: main),
        ])
    }

    static let previews = [
        PCPreview(workspace: "personal-os", revision: 3, layout: layout([window("Visual Studio Code")], [window("Google Chrome")])),
        PCPreview(workspace: "study", revision: 1, layout: layout(
            [window("Adobe Acrobat")],
            [window("Google Chrome", 0, 0, 0.6), window("OneNote", 0.6, 0, 0.4)]
        )),
    ]

    static func desk(_ state: PC.State = .ready, active: String? = nil, isChanged: Bool = false, age: Double = 1, previews: [PCPreview] = previews) -> PC {
        PC(id: id, name: "Schreibtisch", state: state, age: age, workspace: active, session: active == nil ? nil : UUID(), isChanged: isChanged, canRestore: active != nil, previews: previews)
    }

    static func sample(_ kind: String, isMissing: Bool = false) -> MemoryPC? {
        switch kind {
        case "ready": return MemoryPC(desk(), delay: .seconds(3), isMissing: isMissing)
        case "active": return MemoryPC(desk(active: "personal-os"))
        case "changed": return MemoryPC(desk(active: "personal-os", isChanged: true))
        case "locked": return MemoryPC(desk(.locked, active: "personal-os"))
        case "offline": return MemoryPC(desk(.offline))
        case "partial": return MemoryPC(desk(), behaviour: .partial)
        case "silent": return MemoryPC(desk(), behaviour: .silent)
        case "none": return MemoryPC(desk(previews: []))
        case "unknown":
            let pc = MemoryPC(desk())
            pc.isUnreachable = true
            return pc
        default: return nil
        }
    }
}

extension MemoryBackend: PCBackend {
    func pcOverview() async throws -> PCOverview {
        if failure == .offline { throw SyncError.offline }
        guard let pc else { return PCOverview(now: Date.now.timeIntervalSince1970, fresh: 40, pcs: []) }
        return try pc.overview()
    }

    func ask(_ request: PCRequest) async throws -> PCResult {
        guard let pc else { return PCResult(status: "refused", reason: "not_connected") }
        return try await pc.ask(request)
    }

    func result(of request: UUID) async throws -> PCResult? { try pc?.result(of: request) }

    func pcEvents() -> AsyncStream<Void> { pc?.events() ?? AsyncStream { _ in } }
}

extension PCStore {
    static func preview(_ kind: String) -> PCStore {
        let store = PCStore(backend: MemoryBackend(pc: .sample(kind)))
        store.open(MemoryBackend.account.id)
        return store
    }
}
#endif

import SwiftUI

/// The PCs of the account: what they have saved, what is true there now, and asking them for something.
/// Shows only what was read or confirmed, and never sends anything a second time.
@MainActor
@Observable
final class PCStore {
    enum Status: Equatable {
        case ready, locked, offline
        /// This device can't read it at the moment, or hasn't yet.
        case unknown
    }

    /// One workspace on one PC.
    struct Place: Hashable, Codable, Sendable {
        let pc: UUID
        let workspace: String
    }

    struct Entry: Identifiable, Hashable {
        let pc: PC
        let preview: PCPreview
        let name: String
        var id: Place { Place(pc: pc.id, workspace: preview.workspace) }
    }

    struct Pending: Equatable {
        let id: UUID
        let action: PCAction
        let pc: UUID
        let workspace: String?
    }

    struct Message: Equatable {
        let pc: UUID
        let text: String
        var isProblem = false
    }

    private struct Memory: Codable {
        var overview: PCOverview?
        var chosen: Place?
    }

    private(set) var overview: PCOverview?
    private(set) var isSignedIn = false
    /// The database hasn't been extended for PCs yet.
    private(set) var isMissing = false
    private(set) var hasRead = false
    private(set) var pending: Pending?
    private(set) var message: Message?
    /// The workspace that was looked at last.
    private(set) var chosen: Place?

    /// Moves with every attempt to read, so that a status also ages while nothing arrives.
    private var now: Double
    private var readAt: Double?

    @ObservationIgnored private let backend: any PCBackend
    @ObservationIgnored private let folder: URL?
    /// Seconds that also count while the device sleeps.
    @ObservationIgnored private let clock: @MainActor () -> Double
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var account: UUID?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var isDue = false
    @ObservationIgnored private var asking: Task<Void, Never>?

    /// Without a reading for this long, nobody knows any more.
    private static let certainty = 30.0

    init(
        backend: any PCBackend,
        folder: URL? = nil,
        clock: (@MainActor () -> Double)? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.backend = backend
        self.folder = folder
        self.sleep = sleep
        let start = ContinuousClock.now
        let clock = clock ?? { (ContinuousClock.now - start) / .seconds(1) }
        self.clock = clock
        now = clock()
    }

    // MARK: Account

    func open(_ account: UUID) {
        guard self.account != account else { return }
        close()
        self.account = account
        isSignedIn = true
        guard let file, let data = try? Data(contentsOf: file), let memory = try? JSONDecoder().decode(Memory.self, from: data) else { return }
        // The last known arrangements. What is true on the PC now is unknown until it was read.
        (overview, chosen) = (memory.overview, memory.chosen)
    }

    func close() {
        reading?.cancel()
        asking?.cancel()
        (account, reading, asking, readAt, overview, pending, message, chosen) = (nil, nil, nil, nil, nil, nil, nil, nil)
        (isSignedIn, isMissing, hasRead, isDue) = (false, false, false, false)
    }

    private var file: URL? { account.flatMap { folder?.appending(path: $0.uuidString).appending(path: "pcs.json") } }

    private func remember() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Memory(overview: overview, chosen: chosen)).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Turns over whenever listening has to begin anew.
    struct Listening: Equatable {
        let isActive: Bool
        let isSignedIn: Bool
    }

    // MARK: What is true

    var pcs: [PC] { overview?.pcs ?? [] }

    func status(of pc: PC) -> Status {
        guard let readAt, let overview, now - readAt < Self.certainty else { return .unknown }
        // Gone quiet without a goodbye.
        guard pc.state != .offline, pc.age + now - readAt < overview.fresh else { return .offline }
        return pc.state == .locked ? .locked : .ready
    }

    /// The workspace that is running on the PC, as far as that is certain.
    func active(on pc: PC) -> String? {
        switch status(of: pc) {
        case .ready, .locked: pc.workspace
        case .offline, .unknown: nil
        }
    }

    func isActive(_ workspace: String) -> Bool { pcs.contains { active(on: $0) == workspace } }

    /// Everything that can be looked at: a real arrangement and not archived.
    func entries(in library: LibraryStore) -> [Entry] {
        let workspaces = Dictionary(library.workspaces().map { ($0.id, $0.workspace.name) }, uniquingKeysWith: { first, _ in first })
        return pcs.flatMap { pc in
            pc.previews.compactMap { preview in workspaces[preview.workspace].map { Entry(pc: pc, preview: preview, name: $0) } }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Where a workspace has its arrangement. If on several PCs, then the one that can be reached.
    func place(of workspace: String) -> (pc: PC, preview: PCPreview)? {
        let all = pcs.compactMap { pc in pc.preview(of: workspace).map { (pc, $0) } }
        return all.first { active(on: $0.0) == workspace } ?? all.first { status(of: $0.0) == .ready } ?? all.first
    }

    /// What the card begins with: the linked workspace, else the active one, else the last one.
    func start(linked: String?, in library: LibraryStore) -> Place? {
        if let linked { return place(of: linked).map { Place(pc: $0.pc.id, workspace: linked) } }
        let entries = entries(in: library)
        return (entries.first { active(on: $0.pc) == $0.preview.workspace } ?? entries.first { $0.id == chosen } ?? entries.first)?.id
    }

    /// Only looks at it. Nothing is sent.
    func choose(_ place: Place) {
        guard chosen != place else { return }
        chosen = place
        remember()
    }

    func clearMessage() { message = nil }

    // MARK: Reading

    /// Listens for changes, and looks now and then in case one was missed.
    func follow() async {
        guard isSignedIn else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self, backend] in
                for await _ in backend.pcEvents() { await self?.refresh() }
            }
            group.addTask { [weak self] in await self?.look(every: .seconds(20)) }
        }
    }

    /// While somebody is looking at it.
    func look(every pause: Duration = .seconds(4)) async {
        while !Task.isCancelled {
            await refresh()
            do { try await sleep(pause) } catch { return }
        }
    }

    /// Calls during a reading lead to one more, not to a second one beside it.
    func refresh() async {
        guard account != nil else { return }
        isDue = true
        if reading == nil {
            reading = Task { [weak self] in
                while let self, self.isDue, !Task.isCancelled {
                    self.isDue = false
                    await self.read()
                }
                guard !Task.isCancelled else { return }
                self?.reading = nil
            }
        }
        await reading?.value
    }

    private func read() async {
        let account = account
        let started = clock()
        do {
            let new = try await within(.seconds(8)) { [backend] in try await backend.pcOverview() }
            guard self.account == account, !Task.isCancelled else { return }
            let old = overview
            // Counted from the question, so that a slow answer never makes a PC look fresher than it is.
            withAnimation(.pageChange) { (overview, readAt, now, isMissing, hasRead) = (new, started, clock(), false, true) }
            if old?.pcs.map(\.previews) != new.pcs.map(\.previews) || old?.pcs.map(\.name) != new.pcs.map(\.name) { remember() }
        } catch {
            guard self.account == account, !Task.isCancelled else { return }
            withAnimation(.pageChange) {
                now = clock()
                if error as? SyncError == .missingTable { (isMissing, hasRead) = (true, true) }
            }
        }
    }

    // MARK: Asking

    /// Asks once. Until the PC has confirmed it, it is only pending.
    /// - Returns: whether it was sent.
    @discardableResult
    func perform(_ action: PCAction, on pc: UUID, workspace: String? = nil) -> Bool {
        now = clock()
        guard pending == nil, let overview, let readAt, let pc = pcs.first(where: { $0.id == pc }), status(of: pc) == .ready else { return false }
        var request = PCRequest(id: UUID(), pc: pc.id, action: action, session: pc.session, askedAt: overview.now + now - readAt)
        switch action {
        case .start, .change:
            guard let workspace, let preview = pc.preview(of: workspace) else { return false }
            (request.workspace, request.revision) = (workspace, preview.revision)
            choose(Place(pc: pc.id, workspace: workspace))
        case .restore, .keep:
            guard pc.session != nil else { return false }
        }
        message = nil
        pending = Pending(id: request.id, action: action, pc: pc.id, workspace: workspace)
        asking = Task { [weak self, request] in
            guard let result = await self?.carry(request) else { return }
            // What the PC says now, not what was asked for.
            await self?.refresh()
            guard let self, !Task.isCancelled, pending?.id == request.id else { return }
            withAnimation(.pageChange) {
                self.pending = nil
                self.message = Self.describe(result, action).map { Message(pc: request.pc, text: $0.text, isProblem: $0.isProblem) }
            }
        }
        return true
    }

    /// If an answer gets lost, only what has become of the request is asked for.
    private func carry(_ request: PCRequest) async -> PCResult? {
        let started = clock()
        do {
            let answer = try await within(.seconds(8)) { [backend] in try await backend.ask(request) }
            if answer.isFinal { return answer }
        } catch SyncError.missingTable, SyncError.signedOut {
            return PCResult(status: "refused", reason: "not_connected")
        } catch {}
        while !Task.isCancelled {
            let waited = clock() - started
            if waited > 60 { return PCResult(status: "unclear") }
            try? await sleep(.milliseconds(waited < 6 ? 350 : 1000))
            guard !Task.isCancelled else { return nil }
            do {
                if let answer = try await within(.seconds(5), { [backend] in try await backend.result(of: request.id) }) {
                    if answer.isFinal { return answer }
                } else if waited > 12 {
                    // It never arrived, and by now the server would refuse it.
                    return PCResult(status: "expired")
                }
            } catch {}
        }
        return nil
    }

    private func within<T: Sendable>(_ limit: Duration, _ action: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask(operation: action)
            group.addTask {
                try await Task.sleep(for: limit)
                throw SyncError.offline
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    /// A start explains itself by being active.
    nonisolated static func describe(_ result: PCResult, _ action: PCAction) -> (text: String, isProblem: Bool)? {
        let isEnd = action == .restore || action == .keep
        switch result.status {
        case "done":
            return action == .restore ? ("Desktop wiederhergestellt", false) : action == .keep ? ("Anordnung beibehalten", false) : nil
        case "partial":
            return isEnd ? ("Desktop nur teilweise wiederhergestellt", true) : ("\(result.arranged ?? 0) von \(result.total ?? 0) Fenstern angeordnet", true)
        case "failed": return ("Das hat am PC nicht geklappt. Sieh dort nach.", true)
        case "expired", "cancelled": return ("Der PC hat nicht geantwortet. Es wurde nichts verändert.", true)
        case "refused": break
        default: return ("Keine Bestätigung vom PC. Sieh dort nach, was offen ist.", true)
        }
        let text = switch result.reason {
        case "locked": "Der PC ist gesperrt. Es wurde nichts verändert."
        case "offline", "not_connected": "Der PC ist nicht erreichbar. Es wurde nichts verändert."
        case "busy": "Am PC läuft gerade noch etwas anderes."
        case "choice": "Am PC ist unklar, welches Fenster gemeint ist. Starte ihn einmal dort."
        case "missing_windows": "Von diesem Workspace ist kein Fenster geöffnet."
        case "missing_monitor": "Am PC fehlt ein Monitor. Starte ihn einmal dort."
        case "nothing_to_restore": "Die Fenster von vorher gibt es nicht mehr."
        case "not_shared": "Dieser Workspace ist nicht mehr freigegeben."
        case "archived": "Dieser Workspace liegt im Archiv."
        case "too_late": "Der PC hat zu spät geantwortet. Es wurde nichts verändert."
        case "error": "Das hat am PC nicht geklappt. Sieh dort nach."
        default: "Am PC hat sich etwas geändert. Es wurde nichts verändert."
        }
        return (text, true)
    }
}

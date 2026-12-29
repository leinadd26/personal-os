import SwiftUI

/// Keeps this device and the server in step, in the background. The app itself only ever works with
/// the local files, so it stays usable without a connection or an account.
@MainActor
@Observable
final class SyncStore {
    enum Problem: Equatable {
        case offline
        /// The session has ended by itself.
        case signedOut
        case failed(String)
    }

    struct Device: Identifiable, Hashable {
        let id: String
        let name: String
        let kind: DeviceValue.Kind
        let seenAt: Date
        /// Only if the server reports a connection at this moment.
        let isConnected: Bool
    }

    typealias Lanes = @MainActor (_ folder: URL?) -> [any SyncLaneProtocol]

    /// `nil` before signing in.
    private(set) var account: SyncAccount?
    private(set) var isSyncing = false
    private(set) var problem: Problem?
    /// Local changes the server doesn't have yet.
    private(set) var pendingCount = 0
    private(set) var conflicts: [SyncConflict] = []
    /// Something was written by a newer version of the app.
    private(set) var needsUpdate = false
    /// Tables the server doesn't have yet. What belongs there stays on the device until it does.
    private(set) var missingTables: Set<SyncTable> = []
    private var hasStranded = false
    private(set) var lastSync: Date?
    /// A synchronisation has succeeded since this account was opened. `lastSync` may be from an earlier time.
    private(set) var isConfirmed = false

    let deviceName: String
    let deviceKind: DeviceValue.Kind

    private var knownDevices: [String: DeviceValue] = [:]
    private var present: Set<String> = []
    private var isScheduled = false

    @ObservationIgnored private let backend: any SyncBackend
    @ObservationIgnored private let folder: URL?
    @ObservationIgnored private let deviceID: String
    @ObservationIgnored private let makeLanes: Lanes
    @ObservationIgnored private let now: () -> Date
    /// Called with the account before anything of it is read or sent.
    @ObservationIgnored var onOpen: ((UUID) -> Void)?
    /// Called when an account is left, or when there turns out to be none.
    @ObservationIgnored var onClose: (() -> Void)?
    /// How long to wait for further changes before sending.
    @ObservationIgnored private let delay: Duration

    @ObservationIgnored private var lanes: [any SyncLaneProtocol] = []
    @ObservationIgnored private var deviceLane: SyncLane<DeviceValue>?
    @ObservationIgnored private var ownDevice: DeviceValue
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var isDue = false
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var failures = 0

    /// - Parameter lanes: the tables this device takes part in, in the order in which they are read.
    init(
        backend: any SyncBackend,
        folder: URL?,
        deviceID: String,
        name: String,
        kind: DeviceValue.Kind,
        delay: Duration = .seconds(1),
        now: @escaping () -> Date = { .now },
        lanes: @escaping Lanes
    ) {
        self.backend = backend
        self.folder = folder
        self.deviceID = deviceID
        self.delay = delay
        self.now = now
        deviceName = name
        deviceKind = kind
        makeLanes = lanes
        ownDevice = DeviceValue(name: name, kind: kind, seenAt: now())
    }

    // MARK: What the settings show

    /// Also covers changes that could not be sent, but not those that are just on their way.
    var needsAttention: Bool {
        account == nil || problem != nil || needsUpdate || !conflicts.isEmpty || hasStranded
            || pendingCount > 0 && !isSyncing && !isScheduled
    }

    /// The other registered devices, the latest first.
    var otherDevices: [Device] {
        knownDevices.filter { $0.key != deviceID }
            .map { Device(id: $0.key, name: $0.value.name, kind: $0.value.kind, seenAt: $0.value.seenAt, isConnected: present.contains($0.key)) }
            .sorted { $0.seenAt > $1.seenAt }
    }

    // MARK: Account

    /// At launch and on every return to the app.
    func resume() async {
        guard await restore() else { return }
        await synchronize()
    }

    /// Opens the stored session, also without a connection.
    /// - Returns: whether there is an account.
    func restore() async -> Bool {
        if account == nil, let stored = await backend.storedAccount(), account == nil { open(stored) }
        if account == nil { onClose?() }
        return account != nil
    }

    func signIn(email: String, password: String) async throws {
        let account = try await backend.signIn(email: email, password: password)
        close()
        open(account)
        await synchronize()
    }

    /// Everything stays on the device, also what has not been sent yet.
    func signOut() async {
        close()
        await backend.signOut()
    }

    private func open(_ account: SyncAccount) {
        self.account = account
        isConfirmed = false
        problem = nil
        onOpen?(account.id)
        let folder = folder?.appending(path: account.id.uuidString)
        lanes = makeLanes(folder)
        deviceLane = SyncLane(
            .devices,
            folder: folder,
            isAuthor: { [deviceID] in $0 == deviceID },
            values: { [weak self] in self.map { [$0.deviceID: $0.ownDevice] } ?? [:] },
            onReceive: { _, _ in }
        )
        lastSync = lastSyncFile.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Date.self, from: $0) }
        updateState()
        listen(to: account)
    }

    private func close() {
        listening?.cancel()
        scheduled?.cancel()
        running?.cancel()
        (listening, scheduled, running) = (nil, nil, nil)
        (lanes, deviceLane) = ([], nil)
        let wasOpen = account != nil
        account = nil
        isSyncing = false
        isScheduled = false
        problem = nil
        lastSync = nil
        isConfirmed = false
        present = []
        missingTables = []
        failures = 0
        updateState()
        if wasOpen { onClose?() }
    }

    private func listen(to account: SyncAccount) {
        let events = backend.events(for: account, device: deviceID)
        listening = Task { [weak self] in
            for await event in events {
                guard !Task.isCancelled else { return }
                await self?.handle(event)
            }
        }
    }

    private func handle(_ event: SyncEvent) async {
        switch event {
        case .reachable(true), .listening:
            await synchronize()
        case .reachable(false):
            problem = .offline
            present = []
        case .changed(let table, let key, let revision):
            let lane = table == .devices ? deviceLane : lanes.first { $0.table == table }
            // Also reports what this device has just written itself.
            if lane?.knows(key, revision: revision) == false { schedule() }
        case .present(let devices):
            present = devices
        case .signedOut:
            guard account != nil else { return }
            close()
            problem = .signedOut
        }
    }

    // MARK: Synchronising

    /// Call after every local change.
    func noteChange() {
        guard account != nil else { return }
        updateState()
        if pendingCount > 0 { schedule() }
    }

    private func schedule(after wait: Duration? = nil) {
        scheduled?.cancel()
        isScheduled = wait == nil
        scheduled = Task { [weak self, delay] in
            try? await Task.sleep(for: wait ?? delay)
            guard !Task.isCancelled else { return }
            self?.isScheduled = false
            await self?.synchronize()
        }
    }

    /// Reads, then writes what is missing. Calls during a pass lead to one more pass, not to a second one beside it.
    func synchronize() async {
        guard account != nil else { return }
        isDue = true
        if running == nil {
            isSyncing = true
            running = Task { [weak self] in
                while let self, self.isDue, !Task.isCancelled {
                    self.isDue = false
                    await self.pass()
                }
                guard let self, !Task.isCancelled else { return }
                self.running = nil
                self.isSyncing = false
            }
        }
        await running?.value
    }

    private func pass() async {
        guard let account, let deviceLane else { return }
        let lanes: [any SyncLaneProtocol] = self.lanes + [deviceLane]
        if now().timeIntervalSince(ownDevice.seenAt) > Self.presenceInterval { ownDevice.seenAt = now() }
        do {
            try await backend.validate()
            // Again if another device was faster, and for what changed here meanwhile.
            for _ in 0..<4 {
                for lane in lanes {
                    do {
                        try await lane.pull(from: backend)
                        missingTables.remove(lane.table)
                    } catch SyncError.missingTable where lane.table.isAdded {
                        missingTables.insert(lane.table)
                    }
                }
                var isStale = false
                for lane in lanes where !missingTables.contains(lane.table) { if try await lane.push(to: backend) { isStale = true } }
                updateState()
                guard isStale || pendingCount > 0 else { break }
            }
            guard self.account == account, !Task.isCancelled else { return }
            failures = 0
            problem = nil
            lastSync = now()
            isConfirmed = true
            if let lastSyncFile { try? JSONEncoder().encode(now()).write(to: lastSyncFile, options: .atomic) }
        } catch {
            guard self.account == account, !Task.isCancelled else { return }
            updateState()
            switch error as? SyncError {
            case .signedOut:
                close()
                problem = .signedOut
                return
            case .offline: problem = .offline
            case .rejected(let message): problem = .failed(message)
            default: problem = .failed(error.localizedDescription)
            }
            failures += 1
            schedule(after: .seconds(min(300, 15 * failures * failures)))
        }
    }

    /// The own entry is not renewed more often than this, otherwise two devices would keep waking each other.
    private static let presenceInterval: TimeInterval = 600

    private func updateState() {
        pendingCount = lanes.filter { !missingTables.contains($0.table) }.reduce(0) { $0 + $1.pendingCount }
        hasStranded = lanes.contains { missingTables.contains($0.table) && $0.pendingCount > 0 }
        conflicts = lanes.flatMap(\.conflicts)
        needsUpdate = lanes.contains(where: \.hasUnreadable)
        if let deviceLane { knownDevices = deviceLane.known } else { knownDevices = [:] }
    }

    private var lastSyncFile: URL? {
        account.flatMap { folder?.appending(path: $0.id.uuidString).appending(path: "last-sync.json") }
    }

    /// The user's answer to a conflict.
    func resolve(_ conflict: SyncConflict, keepingLocal: Bool) async {
        do {
            try lanes.first { $0.table == conflict.table }?.resolve(conflict.key, keepingLocal: keepingLocal)
            updateState()
        } catch {
            problem = .failed(error.localizedDescription)
            return
        }
        await synchronize()
    }
}

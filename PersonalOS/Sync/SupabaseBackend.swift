import Foundation
import Network
import Supabase

/// The private Personal OS project. The publishable key is meant to be part of an app: without a
/// signed-in owner it opens nothing.
enum SyncConfiguration {
    static let url = URL(string: "https://ymzybhkgjxiidhibwiig.supabase.co")!
    static let publishableKey = "sb_publishable__MC5jQKrOv4S_HRHOtTz5A_wMQ9FOaz"
}

final class SupabaseBackend: SyncBackend {
    private let client = SupabaseClient(
        supabaseURL: SyncConfiguration.url,
        supabaseKey: SyncConfiguration.publishableKey,
        // The session lives in the keychain, which is the library's default.
        options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
    )

    // MARK: Account

    func storedAccount() async -> SyncAccount? {
        client.auth.currentSession.map { SyncAccount(id: $0.user.id, email: $0.user.email) }
    }

    func signIn(email: String, password: String) async throws -> SyncAccount {
        do {
            let session = try await client.auth.signIn(email: email, password: password)
            return SyncAccount(id: session.user.id, email: session.user.email)
        } catch let AuthError.api(message, code, _, _) {
            throw code == .invalidCredentials ? SyncError.wrongCredentials : .rejected(message)
        } catch {
            throw Self.translate(error)
        }
    }

    func signOut() async {
        // Only this device. Without a connection the session is still removed here.
        try? await client.auth.signOut(scope: .local)
    }

    func validate() async throws {
        do {
            _ = try await client.auth.session
        } catch {
            throw Self.translate(error)
        }
    }

    // MARK: Rows

    private struct Key: Decodable {
        let record_key: String
        let revision: Int
    }

    private struct Row: Decodable {
        let record_key: String
        let payload: AnyJSON
        let revision: Int
        let is_deleted: Bool
    }

    private struct New: Encodable {
        let record_key: String
        let payload: AnyJSON
        let revision = 1
    }

    private struct Change: Encodable {
        let payload: AnyJSON
        let revision: Int
        let is_deleted = false
    }

    private static let pageSize = 500

    func revisions(in table: SyncTable) async throws -> [String: Int] {
        try await translating {
            var all: [String: Int] = [:]
            while true {
                let page: [Key] = try await client.from(table.rawValue)
                    .select("record_key,revision")
                    .order("record_key")
                    .range(from: all.count, to: all.count + Self.pageSize - 1)
                    .execute().value
                for key in page { all[key.record_key] = key.revision }
                if page.count < Self.pageSize { return all }
            }
        }
    }

    func records(in table: SyncTable, keys: [String]) async throws -> [SyncRecord] {
        try await translating {
            var all: [SyncRecord] = []
            // In portions, because the keys are part of the address.
            for start in stride(from: 0, to: keys.count, by: 50) {
                let rows: [Row] = try await client.from(table.rawValue)
                    .select("record_key,payload,revision,is_deleted")
                    .in("record_key", values: Array(keys[start..<min(start + 50, keys.count)]))
                    .execute().value
                for row in rows {
                    all.append(SyncRecord(key: row.record_key, payload: try JSONEncoder().encode(row.payload), revision: row.revision, isDeleted: row.is_deleted))
                }
            }
            return all
        }
    }

    func write(_ payload: Data, to key: String, in table: SyncTable, after revision: Int?) async throws -> Int? {
        try await translating {
            let json = try JSONDecoder().decode(AnyJSON.self, from: payload)
            let owner = try await client.auth.session.user.id
            do {
                let rows: [Key]
                if let revision {
                    rows = try await client.from(table.rawValue)
                        .update(Change(payload: json, revision: revision + 1))
                        .eq("owner_id", value: owner)
                        .eq("record_key", value: key)
                        .eq("revision", value: revision)
                        .select("record_key,revision")
                        .execute().value
                } else {
                    rows = try await client.from(table.rawValue)
                        .insert(New(record_key: key, payload: json))
                        .select("record_key,revision")
                        .execute().value
                }
                return rows.first?.revision
            } catch let error as PostgrestError where ["23505", "P0001"].contains(error.code) {
                // The row exists already, or the server's check found another revision.
                return nil
            }
        }
    }

    private func translating<T>(_ action: () async throws -> T) async throws -> T {
        do { return try await action() } catch { throw Self.translate(error) }
    }

    private static func translate(_ error: any Error) -> any Error {
        switch error {
        case is SyncError, is CancellationError: return error
        case is URLError: return SyncError.offline
        case AuthError.sessionMissing: return SyncError.signedOut
        case let AuthError.api(message, _, _, response):
            // A session that can no longer be renewed. Anything else, such as a server that is down, passes.
            return [400, 401, 403].contains(response.statusCode) ? SyncError.signedOut : .rejected(message)
        // PostgREST doesn't know the table or function, or the database itself doesn't.
        case let error as PostgrestError where ["PGRST205", "PGRST202", "42P01", "42883"].contains(error.code): return SyncError.missingTable
        case let error as PostgrestError: return SyncError.rejected(error.message)
        default: return SyncError.rejected(error.localizedDescription)
        }
    }

    // MARK: Events

    func events(for account: SyncAccount, device: String) -> AsyncStream<SyncEvent> {
        AsyncStream { continuation in
            let task = Task { [self] in
                await withTaskGroup(of: Void.self) { group in
                    group.addTask {
                        for await path in NWPathMonitor() { continuation.yield(.reachable(path.status == .satisfied)) }
                    }
                    group.addTask { [client] in
                        for await (event, _) in client.auth.authStateChanges where event == .signedOut {
                            continuation.yield(.signedOut)
                        }
                    }
                    group.addTask { await self.reportChanges(in: SyncTable.allCases.filter { !$0.isAdded }, "personal-os-changes", to: continuation) }
                    // On a channel of their own: a table that is missing would silence all others.
                    group.addTask { await self.reportChanges(in: SyncTable.added, "personal-os-todos", to: continuation) }
                    group.addTask { await self.reportPresence(of: device, account: account, to: continuation) }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func reportChanges(in tables: [SyncTable], _ name: String, to continuation: AsyncStream<SyncEvent>.Continuation) async {
        await follow {
            let channel = client.channel(name)
            let tokens = tables.map { table in
                channel.onPostgresChange(AnyAction.self, schema: "public", table: table.rawValue) { action in
                    let record: [String: AnyJSON]
                    switch action {
                    case .insert(let action): record = action.record
                    case .update(let action): record = action.record
                    case .delete: return
                    }
                    guard let key = record["record_key"]?.stringValue, let revision = record["revision"]?.intValue else { return }
                    continuation.yield(.changed(table, key: key, revision: revision))
                }
            }
            return (channel, tokens)
        } onJoin: { _ in
            continuation.yield(.listening)
        }
    }

    /// Presence says which devices are connected right now. The channel carries nothing but the random
    /// device ID, under a name that only the own devices know.
    private func reportPresence(of device: String, account: SyncAccount, to continuation: AsyncStream<SyncEvent>.Continuation) async {
        let present = PresentDevices()
        await follow {
            let channel = client.channel("personal-os-\(account.id.uuidString.lowercased())") { $0.presence.key = device }
            let token = channel.onPresenceChange { action in
                continuation.yield(.present(present.update(
                    joins: action.joins.map { ($0.value.ref, $0.key) },
                    leaves: action.leaves.map(\.value.ref)
                )))
            }
            return (channel, [token])
        } onJoin: { channel in
            await channel.track(state: ["device": .string(device)])
        } onLeave: {
            // Whoever is still there is reported again after joining.
            present.reset()
            continuation.yield(.present([]))
        }
    }

    /// Stays subscribed. The library reconnects by itself; if it gives up, a new channel takes over.
    private func follow(
        _ make: () -> (RealtimeChannelV2, [RealtimeSubscription]),
        onJoin: @escaping @Sendable (RealtimeChannelV2) async -> Void,
        onLeave: @escaping @Sendable () -> Void = {}
    ) async {
        while !Task.isCancelled {
            let (channel, tokens) = make()
            let observer = Task {
                for await status in channel.statusChange {
                    if status == .subscribed { await onJoin(channel) } else { onLeave() }
                }
            }
            try? await channel.subscribeWithError()
            var misses = 0
            while !Task.isCancelled, misses < 2 {
                try? await Task.sleep(for: .seconds(15))
                misses = channel.status == .subscribed ? 0 : misses + 1
            }
            observer.cancel()
            tokens.forEach { $0.cancel() }
            await client.removeChannel(channel)
            onLeave()
        }
    }
}

// MARK: - PCs

extension SupabaseBackend: PCBackend {
    private struct Asked: Encodable { let p_request: UUID }

    func pcOverview() async throws -> PCOverview {
        try await translating { try JSONDecoder().decode(PCOverview.self, from: try await client.rpc("pc_overview").execute().data) }
    }

    func ask(_ request: PCRequest) async throws -> PCResult {
        try await translating { try JSONDecoder().decode(PCResult.self, from: try await client.rpc("pc_send", params: request).execute().data) }
    }

    func result(of request: UUID) async throws -> PCResult? {
        try await translating { try JSONDecoder().decode(PCResult?.self, from: try await client.rpc("pc_command", params: Asked(p_request: request)).execute().data) }
    }

    /// On a channel of its own: a missing table would silence all others.
    func pcEvents() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task { [self] in
                await follow {
                    let channel = client.channel("personal-os-pcs")
                    let tokens = ["pc_devices", "pc_commands"].map { table in
                        channel.onPostgresChange(AnyAction.self, schema: "public", table: table) { _ in continuation.yield() }
                    }
                    return (channel, tokens)
                } onJoin: { _ in
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Counts connections, not devices: after a short interruption a device can be listed twice for a moment.
private final class PresentDevices: @unchecked Sendable {
    private let lock = NSLock()
    private var devices: [String: String] = [:]

    func reset() { lock.withLock { devices = [:] } }

    func update(joins: [(ref: String, device: String)], leaves: [String]) -> Set<String> {
        lock.withLock {
            for ref in leaves { devices[ref] = nil }
            for join in joins { devices[join.ref] = join.device }
            return Set(devices.values)
        }
    }
}

/// The random ID of this installation. Kept in the keychain, so that a new installation stays the same device.
enum DeviceIdentity {
    static func load() -> String {
        let storage = KeychainLocalStorage(service: "com.leinadd26.personalos.device"), key = "device-id"
        if let data = try? storage.retrieve(key: key), let id = String(data: data, encoding: .utf8), !id.isEmpty { return id }
        // Also in the settings, in case the keychain can't be read before the first unlock.
        let id = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        try? storage.store(key: key, value: Data(id.utf8))
        return id
    }
}

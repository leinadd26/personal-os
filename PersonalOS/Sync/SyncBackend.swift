import Foundation

/// The tables on the server. Every row belongs to the signed-in account and has a stable key.
enum SyncTable: String, CaseIterable, Codable, Sendable {
    case activities
    case workspaces
    case templates
    case plans = "day_plans"
    case runs = "day_runs"
    case devices
    case todos
    case routines
    case routineCompletions = "routine_completions"

    /// Came later than the others. Until they are added to the server, everything else still works.
    static let added: [SyncTable] = [.todos, .routines, .routineCompletions]
    var isAdded: Bool { Self.added.contains(self) }
}

/// One row. The payload is JSON; only the lanes know what it means.
struct SyncRecord: Sendable, Equatable {
    let key: String
    var payload: Data
    var revision: Int
    var isDeleted = false
}

struct SyncAccount: Codable, Hashable, Sendable {
    let id: UUID
    let email: String?
}

enum SyncError: Error, Equatable {
    case offline
    /// The session has ended. The user has to sign in again.
    case signedOut
    case wrongCredentials
    /// The server doesn't have this table yet.
    case missingTable
    case rejected(String)
}

/// Only a reason to read again. What counts is always what is read afterwards.
enum SyncEvent: Sendable, Equatable {
    case reachable(Bool)
    /// Changes are being reported from now on. Earlier ones may have been missed.
    case listening
    case changed(SyncTable, key: String, revision: Int)
    /// The devices that are connected at this moment.
    case present(Set<String>)
    case signedOut
}

/// The seam between the synchronisation and the server. Tests replace it with `MemoryBackend`.
protocol SyncBackend: Sendable {
    /// The account of the stored session, also without a connection.
    func storedAccount() async -> SyncAccount?
    func signIn(email: String, password: String) async throws -> SyncAccount
    func signOut() async

    /// Makes sure that the session is still valid, before anything is read or written.
    func validate() async throws
    func revisions(in table: SyncTable) async throws -> [String: Int]
    func records(in table: SyncTable, keys: [String]) async throws -> [SyncRecord]
    /// Writes only if the row is still at `revision`, or doesn't exist yet if that is `nil`.
    /// - Returns: the new revision, or `nil` if the row has changed meanwhile.
    func write(_ payload: Data, to key: String, in table: SyncTable, after revision: Int?) async throws -> Int?

    /// Runs until its task is cancelled.
    func events(for account: SyncAccount, device: String) -> AsyncStream<SyncEvent>
}

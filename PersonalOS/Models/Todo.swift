import Foundation

/// Something to do once, on a day. It takes no time in the plan and belongs to no block.
struct Todo: Identifiable, Codable, Hashable, Sendable {
    struct Completion: Codable, Hashable, Sendable {
        /// The day on which it was ticked off, which may be later than the day it was meant for.
        let day: CalendarDay
        let at: Date
    }

    let id: UUID
    var title: String
    var day: CalendarDay
    /// With a time the iPhone reminds of it, once.
    var time: ClockTime?
    var completion: Completion?
    /// Kept as a mark, so that a deletion reaches the other devices too.
    var isDeleted = false
    let createdAt: Date
    var changedAt: Date
}

/// Everything about to-dos and routines on this device. Plans and runs know nothing of it.
struct TodoBook: Codable, Hashable, Sendable {
    var version = 1
    /// The account these belong to, once there was one.
    var accountID: UUID?
    var todos: [UUID: Todo] = [:]
    var routines: [UUID: Routine] = [:]
    /// What was ticked off, by the occurrence's stable name.
    var completions: [String: RoutineCompletion] = [:]
}

/// One line in a day's list, from a to-do or from a routine.
struct TodoEntry: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case todo(UUID)
        case routine(UUID)
    }

    enum State: Hashable, Sendable {
        case open
        case done
        /// A later date of a fixed schedule. It is nothing to tick off yet.
        case planned
        /// The same, but it moves with the day on which the routine is actually done.
        case preliminary
    }

    let source: Source
    let title: String
    /// The day it was meant for.
    let day: CalendarDay
    let time: ClockTime?
    let state: State
    /// Whether a tap can tick it off, or take that back.
    let canToggle: Bool

    var id: String {
        switch source {
        case .todo(let id): id.uuidString
        case .routine(let id): RoutineCompletion.key(id, due: day)
        }
    }

    var isRoutine: Bool { if case .routine = source { true } else { false } }
    var isDone: Bool { state == .done }

    /// What has a time first, by date and time, then what has none. Names settle the rest, so the order
    /// never changes by itself. The lists and the widget all use it.
    static func inOrder(_ lhs: TodoEntry, _ rhs: TodoEntry) -> Bool {
        func rank(_ entry: TodoEntry) -> (Int, CalendarDay, Int) {
            (entry.time == nil ? 1 : 0, entry.day, entry.time.map { $0.hour * 60 + $0.minute } ?? 0)
        }
        let (left, right) = (rank(lhs), rank(rhs))
        if left != right { return left < right }
        let order = lhs.title.localizedStandardCompare(rhs.title)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
}

// MARK: - Storage

protocol TodoStorage: Sendable {
    /// `nil` if nothing has been stored yet.
    func load() -> TodoBook?
    func save(_ book: TodoBook) throws
    /// Puts the book of an account aside while another account is in use.
    func park(_ book: TodoBook) throws
    func parked(for account: UUID) -> TodoBook?
}

struct TodoArchive: TodoStorage {
    /// `nil` keeps nothing, for previews and tests.
    let folder: URL?

    static let device = TodoArchive(folder: URL.applicationSupportDirectory.appending(path: "Todos"))
    static let none = TodoArchive(folder: nil)

    private var file: URL? { folder?.appending(path: "todos.json") }
    private func file(of account: UUID) -> URL? { folder?.appending(path: "todos-\(account.uuidString).json") }

    func load() -> TodoBook? { file.flatMap(read) }
    func save(_ book: TodoBook) throws { try write(book, to: file) }
    func parked(for account: UUID) -> TodoBook? { file(of: account).flatMap(read) }

    func park(_ book: TodoBook) throws {
        guard let account = book.accountID else { return }
        try write(book, to: file(of: account))
    }

    private func read(_ file: URL) -> TodoBook? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        if let data = try? Data(contentsOf: file), let book = try? JSONDecoder().decode(TodoBook.self, from: data) { return book }
        // Put aside instead of being overwritten by the next change.
        try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("damaged-\(UUID().uuidString)"))
        return nil
    }

    private func write(_ book: TodoBook, to file: URL?) throws {
        guard let folder, let file else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(book).write(to: file, options: .atomic)
    }
}

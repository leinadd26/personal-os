import Foundation
import UserNotifications

/// One reminder that should be waiting on this device.
struct Reminder: Hashable, Sendable {
    /// Names the entry and the time, so that every change makes another one.
    let id: String
    let title: String
    let date: Date

    private static let prefix = "todo/"
    /// The system keeps no more than 64 per app.
    static let limit = 60

    private init(entryID: String, title: String, day: CalendarDay, time: ClockTime) {
        id = "\(Self.prefix)\(entryID)/\(day.id)/\(time.title)"
        self.title = title
        date = day.date(at: time)
    }

    static func isOurs(_ id: String) -> Bool { id.hasPrefix(prefix) }

    /// Everything open with a time ahead. Later dates of a routine only follow once this one is done.
    @MainActor
    static func all(in todos: TodoStore) -> [Reminder] {
        let now = todos.now()
        let single = todos.book.todos.values.compactMap { todo -> Reminder? in
            guard !todo.isDeleted, todo.completion == nil, let time = todo.time else { return nil }
            return Reminder(entryID: todo.id.uuidString, title: todo.title, day: todo.day, time: time)
        }
        let routines = todos.book.routines.values.compactMap { routine -> Reminder? in
            guard routine.isActive, let time = routine.time else { return nil }
            return Reminder(entryID: routine.id.uuidString, title: routine.name, day: todos.due(routine), time: time)
        }
        return Array((single + routines).filter { $0.date > now }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(limit))
    }

    /// The entries that are still open, for reminders that have already been shown.
    @MainActor
    static func openIDs(in todos: TodoStore) -> Set<String> {
        var ids: Set<String> = []
        for todo in todos.book.todos.values where !todo.isDeleted && todo.completion == nil {
            if let time = todo.time { ids.insert(Reminder(entryID: todo.id.uuidString, title: "", day: todo.day, time: time).id) }
        }
        for routine in todos.book.routines.values where routine.isActive {
            if let time = routine.time { ids.insert(Reminder(entryID: routine.id.uuidString, title: "", day: todos.due(routine), time: time).id) }
        }
        return ids
    }
}

enum ReminderPermission: String, Sendable {
    case undecided, allowed, denied
}

/// The seam to the system's notifications.
protocol ReminderCenter: Sendable {
    func permission() async -> ReminderPermission
    func ask() async -> ReminderPermission
    /// Identifier and text of what is waiting.
    func waiting() async -> [String: String]
    func shown() async -> [String]
    func add(_ reminder: Reminder) async
    func remove(waiting: [String], shown: [String])
    /// Called when a reminder is tapped.
    @MainActor func listen(_ onOpen: @escaping @MainActor () -> Void)
}

/// Keeps the waiting reminders equal to what is open. Compares instead of keeping books of its own,
/// so nothing is left over or doubled after a restart.
@MainActor
@Observable
final class Reminders {
    private(set) var permission = ReminderPermission.undecided

    @ObservationIgnored var onOpen: (() -> Void)?
    @ObservationIgnored private let center: any ReminderCenter
    @ObservationIgnored private var wanted: (reminders: [Reminder], open: Set<String>)?
    @ObservationIgnored private var working: Task<Void, Never>?

    init(center: any ReminderCenter) {
        self.center = center
        center.listen { [weak self] in self?.onOpen?() }
    }

    func checkPermission() async { permission = await center.permission() }

    /// Asked for when a time has just been chosen, never at launch.
    func ask() async {
        await checkPermission()
        if permission == .undecided { permission = await center.ask() }
    }

    /// Call after every change. Only the latest state counts, however fast they follow each other.
    func update(_ todos: TodoStore) {
        wanted = (Reminder.all(in: todos), Reminder.openIDs(in: todos))
        guard working == nil else { return }
        working = Task { [weak self] in
            while let self, let wanted = self.wanted {
                self.wanted = nil
                await self.apply(wanted.reminders, open: wanted.open)
            }
            self?.working = nil
        }
    }

    /// Waits until everything has been handed over.
    func settle() async { await working?.value }

    private func apply(_ reminders: [Reminder], open: Set<String>) async {
        let waiting = await center.waiting().filter { Reminder.isOurs($0.key) }
        let shown = await center.shown().filter(Reminder.isOurs)
        let ids = Set(reminders.map(\.id))
        center.remove(waiting: waiting.keys.filter { !ids.contains($0) }, shown: shown.filter { !open.contains($0) })
        for reminder in reminders where waiting[reminder.id] != reminder.title { await center.add(reminder) }
    }
}

final class SystemReminderCenter: NSObject, ReminderCenter, UNUserNotificationCenterDelegate {
    @MainActor private var onOpen: (@MainActor () -> Void)?

    private var center: UNUserNotificationCenter { .current() }

    func permission() async -> ReminderPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .undecided
        case .denied: .denied
        default: .allowed
        }
    }

    func ask() async -> ReminderPermission {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        return await permission()
    }

    func waiting() async -> [String: String] {
        Dictionary(await center.pendingNotificationRequests().map { ($0.identifier, $0.content.title) }, uniquingKeysWith: { $1 })
    }

    func shown() async -> [String] { await center.deliveredNotifications().map(\.request.identifier) }

    func add(_ reminder: Reminder) async {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.sound = .default
        // By the clock on the wall. Without permission the system keeps it back by itself.
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }

    func remove(waiting: [String], shown: [String]) {
        if !waiting.isEmpty { center.removePendingNotificationRequests(withIdentifiers: waiting) }
        if !shown.isEmpty { center.removeDeliveredNotifications(withIdentifiers: shown) }
    }

    @MainActor func listen(_ onOpen: @escaping @MainActor () -> Void) {
        self.onOpen = onOpen
        center.delegate = self
    }

    // Also while the app is open. Otherwise the one reminder would pass unseen.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let isOpened = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        if isOpened, Reminder.isOurs(response.notification.request.identifier) { await open() }
    }

    @MainActor private func open() { onOpen?() }
}

#if DEBUG
/// Stands in for the system in tests and previews.
final class MemoryReminderCenter: ReminderCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var state: ReminderPermission
    private let answer: ReminderPermission
    private var requests: [String: Reminder] = [:]
    private var delivered: Set<String> = []
    private var additions = 0

    /// - Parameter answer: what the user will say when asked.
    init(permission: ReminderPermission = .allowed, answer: ReminderPermission = .allowed) {
        (state, self.answer) = (permission, answer)
    }

    var reminders: [Reminder] { lock.withLock { requests.values.sorted { $0.date < $1.date } } }
    var shownIDs: Set<String> { lock.withLock { delivered } }
    var addCount: Int { lock.withLock { additions } }

    /// Lets the time pass, as the system would.
    func deliver(until now: Date) {
        lock.withLock {
            for reminder in requests.values where reminder.date <= now {
                requests[reminder.id] = nil
                delivered.insert(reminder.id)
            }
        }
    }

    func permission() async -> ReminderPermission { lock.withLock { state } }
    func ask() async -> ReminderPermission { lock.withLock { state = answer; return state } }
    func waiting() async -> [String: String] { lock.withLock { requests.mapValues(\.title) } }
    func shown() async -> [String] { lock.withLock { Array(delivered) } }
    func add(_ reminder: Reminder) async { lock.withLock { requests[reminder.id] = reminder; additions += 1 } }
    func remove(waiting: [String], shown: [String]) {
        lock.withLock {
            waiting.forEach { requests[$0] = nil }
            shown.forEach { delivered.remove($0) }
        }
    }
    @MainActor func listen(_ onOpen: @escaping @MainActor () -> Void) {}
}
#endif

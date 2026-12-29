import Foundation

/// To-dos and routines are changed on both devices. So two changes are put together field by field:
/// what only one side touched is kept from that side, and only for the same field does the later one count.
private struct Merge {
    let localIsLater: Bool

    func callAsFunction<T: Equatable>(_ base: T?, _ local: T, _ remote: T) -> T {
        if local == remote || base == remote { return local }
        if base == local { return remote }
        return localIsLater ? local : remote
    }
}

struct TodoValue: SyncValue {
    var version = Self.currentVersion
    let todo: Todo

    func isSame(as other: TodoValue) -> Bool {
        var mine = todo
        mine.changedAt = other.todo.changedAt
        return mine == other.todo
    }

    static func merged(base: TodoValue?, local: TodoValue, remote: TodoValue) -> TodoValue? {
        let merge = Merge(localIsLater: local.todo.changedAt > remote.todo.changedAt)
        let (base, local, remote) = (base?.todo, local.todo, remote.todo)
        var todo = remote
        todo.title = merge(base?.title, local.title, remote.title)
        todo.isDeleted = merge(base?.isDeleted, local.isDeleted, remote.isDeleted)
        // Day and time belong together.
        let when = merge(base.map { When(day: $0.day, time: $0.time) }, When(day: local.day, time: local.time), When(day: remote.day, time: remote.time))
        (todo.day, todo.time) = (when.day, when.time)
        if let mine = local.completion, let theirs = remote.completion, base?.completion == nil {
            // Ticked off on both sides: it was done when it was done first.
            todo.completion = mine.at < theirs.at ? mine : theirs
        } else {
            todo.completion = merge(base.map(\.completion), local.completion, remote.completion)
        }
        todo.changedAt = max(local.changedAt, remote.changedAt)
        return TodoValue(todo: todo)
    }

    private struct When: Equatable {
        let day: CalendarDay
        let time: ClockTime?
    }
}

struct RoutineValue: SyncValue {
    var version = Self.currentVersion
    let routine: Routine

    func isSame(as other: RoutineValue) -> Bool {
        var mine = routine
        mine.changedAt = other.routine.changedAt
        return mine == other.routine
    }

    static func merged(base: RoutineValue?, local: RoutineValue, remote: RoutineValue) -> RoutineValue? {
        let merge = Merge(localIsLater: local.routine.changedAt > remote.routine.changedAt)
        let (base, local, remote) = (base?.routine, local.routine, remote.routine)
        var routine = remote
        routine.name = merge(base?.name, local.name, remote.name)
        routine.schedule = merge(base?.schedule, local.schedule, remote.schedule)
        routine.time = merge(base.map(\.time), local.time, remote.time)
        routine.isArchived = merge(base?.isArchived, local.isArchived, remote.isArchived)
        routine.changedAt = max(local.changedAt, remote.changedAt)
        return RoutineValue(routine: routine)
    }
}

struct CompletionValue: SyncValue {
    var version = Self.currentVersion
    let completion: RoutineCompletion

    func isSame(as other: CompletionValue) -> Bool {
        var mine = completion
        mine.changedAt = other.completion.changedAt
        return mine == other.completion
    }

    static func merged(base: CompletionValue?, local: CompletionValue, remote: CompletionValue) -> CompletionValue? {
        let (mine, theirs) = (local.completion, remote.completion)
        // Both did it, so the first time counts. Otherwise the later decision does.
        if mine.isDone, theirs.isDone { return mine.at < theirs.at ? local : remote }
        return mine.changedAt > theirs.changedAt ? local : remote
    }
}

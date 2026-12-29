import Foundation

/// To-dos and routines. Knows nothing of plans and runs, so neither can ever change the other.
@MainActor
@Observable
final class TodoStore {
    /// What a day's list shows.
    struct Day: Equatable {
        var open: [TodoEntry] = []
        /// Left over from earlier days. Only today has any.
        var overdue: [TodoEntry] = []
        /// Later dates of a routine, nothing to tick off yet.
        var expected: [TodoEntry] = []
        var done: [TodoEntry] = []

        var openCount: Int { open.count + overdue.count }
        var isEmpty: Bool { open.isEmpty && overdue.isEmpty && expected.isEmpty && done.isEmpty }
    }

    private(set) var book: TodoBook
    private(set) var today: CalendarDay
    /// The latest change could not be written yet.
    private(set) var isUnsaved = false
    /// Can be brought back for a moment.
    private(set) var lastRemoval: Todo?
    private(set) var selectedRoutine: UUID?
    /// A field of the routine page is being typed in.
    var isTyping = false

    /// Called after every change, whether made here or received.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let archive: any TodoStorage
    @ObservationIgnored let now: () -> Date

    /// - Parameter sample: contents to start with, for previews and tests.
    init(archive: any TodoStorage = TodoArchive.none, sample: TodoBook? = nil, now: @escaping () -> Date = { .now }) {
        self.archive = archive
        self.now = now
        today = CalendarDay(now())
        book = archive.load() ?? sample ?? TodoBook()
    }

    /// Call whenever the date may have changed.
    func refresh() {
        let current = CalendarDay(now())
        if current != today { today = current }
        // The clock or the time zone may have changed, and reminders with it.
        onChange?()
    }

    private func persist() {
        do {
            try archive.save(book)
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
        onChange?()
    }

    func retrySaving() { if isUnsaved { persist() } }

    /// Every account has a book of its own. What was written before the first sign-in goes along with it.
    func use(account: UUID) {
        guard book.accountID != account else { return }
        if book.accountID != nil {
            // Without a safe copy nothing is exchanged.
            guard (try? archive.park(book)) != nil else { return }
            book = archive.parked(for: account) ?? TodoBook()
            lastRemoval = nil
            selectedRoutine = nil
        }
        book.accountID = account
        persist()
    }

    // MARK: Days

    func day(_ day: CalendarDay) -> Day {
        var result = Day()
        for entry in entries(in: day...day)[day] ?? [] {
            switch entry.state {
            case .open: result.open.append(entry)
            case .done: result.done.append(entry)
            case .planned, .preliminary: result.expected.append(entry)
            }
        }
        guard day == today else { return result }
        for todo in book.todos.values where !todo.isDeleted {
            if todo.completion == nil, todo.day < today { result.overdue.append(entry(todo)) }
            if todo.completion?.day == today, todo.day != today { result.done.append(entry(todo)) }
        }
        for routine in book.routines.values where routine.isActive {
            let due = due(routine)
            if due < today { result.overdue.append(entry(routine, on: due, .open)) }
        }
        for completion in book.completions.values where completion.isDone && completion.day == today && completion.due != today {
            if let entry = entry(completion) { result.done.append(entry) }
        }
        result.overdue.sort(by: TodoEntry.inOrder)
        result.done.sort(by: TodoEntry.inOrder)
        return result
    }

    /// For the widget: everything that is open or will be, however far away.
    var glance: TodoGlance {
        var open = book.todos.values.filter { !$0.isDeleted && $0.completion == nil }.map { entry($0) }
        open += book.routines.values.filter(\.isActive).map { entry($0, on: due($0), .open) }
        // Whatever is further away than that finds its way in long before its day.
        let next = open.sorted { ($0.day, $0.id) < ($1.day, $1.id) }.prefix(100).sorted(by: TodoEntry.inOrder)
        return TodoGlance(
            items: next.map { TodoGlance.Item(title: $0.title, day: $0.day.id, time: $0.time?.title) },
            doneOn: day(today).done.isEmpty ? nil : today.id
        )
    }

    /// Every entry on the day it was meant for.
    func entries(in span: ClosedRange<CalendarDay>) -> [CalendarDay: [TodoEntry]] {
        var days: [CalendarDay: [TodoEntry]] = [:]
        for todo in book.todos.values where !todo.isDeleted && span.contains(todo.day) {
            days[todo.day, default: []].append(entry(todo))
        }
        for completion in book.completions.values where completion.isDone && span.contains(completion.due) {
            if let entry = entry(completion) { days[completion.due, default: []].append(entry) }
        }
        for routine in book.routines.values where routine.isActive {
            let due = due(routine)
            for date in routine.schedule.dates(from: due, today: today, in: span) {
                let state: TodoEntry.State = date == due ? .open : routine.schedule.basis == .fixed ? .planned : .preliminary
                let entry = entry(routine, on: date, state)
                // Ticked off in an earlier schedule already.
                guard book.completions[entry.id]?.isDone != true else { continue }
                days[date, default: []].append(entry)
            }
        }
        return days.mapValues { $0.sorted(by: TodoEntry.inOrder) }
    }

    private func entry(_ todo: Todo) -> TodoEntry {
        TodoEntry(source: .todo(todo.id), title: todo.title, day: todo.day, time: todo.time, state: todo.completion == nil ? .open : .done, canToggle: true)
    }

    private func entry(_ routine: Routine, on day: CalendarDay, _ state: TodoEntry.State) -> TodoEntry {
        TodoEntry(source: .routine(routine.id), title: routine.name, day: day, time: routine.time, state: state, canToggle: state == .open)
    }

    private func entry(_ completion: RoutineCompletion) -> TodoEntry? {
        guard let routine = book.routines[completion.routineID] else { return nil }
        // Only the latest tick can be taken back. Everything after it was built on the earlier ones.
        let isLatest = routine.isActive && position(routine).latest?.id == completion.id
        return TodoEntry(source: .routine(routine.id), title: routine.name, day: completion.due, time: nil, state: .done, canToggle: isLatest)
    }

    // MARK: Ticking off

    /// An entry that is out of date changes nothing, so a second tap can't reach the next date.
    func setDone(_ entry: TodoEntry, _ isDone: Bool) {
        guard entry.canToggle, entry.isDone != isDone else { return }
        let now = now()
        switch entry.source {
        case .todo(let id):
            guard var todo = book.todos[id], !todo.isDeleted, (todo.completion != nil) != isDone else { return }
            todo.completion = isDone ? Todo.Completion(day: CalendarDay(now), at: now) : nil
            todo.changedAt = now
            book.todos[id] = todo
        case .routine(let id):
            guard let routine = book.routines[id], routine.isActive else { return }
            let position = position(routine)
            if isDone {
                guard position.due == entry.day else { return }
                let new = RoutineCompletion(routineID: id, due: entry.day, day: CalendarDay(now), at: now, series: routine.schedule.series, isDone: true, changedAt: now)
                book.completions[new.id] = new
            } else {
                guard var latest = position.latest, latest.due == entry.day else { return }
                latest.isDone = false
                latest.changedAt = now
                book.completions[latest.id] = latest
            }
        }
        persist()
    }

    // MARK: To-dos

    static let titleLimit = 90

    func problem(_ draft: TodoDraft) -> TodoDraft.Problem? {
        if draft.trimmedTitle.isEmpty { return .empty }
        guard let time = draft.time, draft.day.date(at: time) <= now() else { return nil }
        // An old reminder that isn't touched is no mistake.
        if let original = draft.original, original.day == draft.day, original.time == time { return nil }
        return .timeHasPassed
    }

    /// Repeating it changes nothing, because the draft already carries the identity.
    @discardableResult
    func save(_ draft: TodoDraft) -> Bool {
        // The last text counts, even if Return came right after it.
        var draft = draft
        draft.read(at: now())
        guard problem(draft) == nil else { return false }
        let title = String(draft.trimmedTitle.prefix(Self.titleLimit)), now = now()
        if var todo = book.todos[draft.id] {
            guard draft.original != nil, !todo.isDeleted, (todo.title, todo.day) != (title, draft.day) || todo.time != draft.time else { return true }
            // Only what was changed here, so that a change received meanwhile stays.
            if title != draft.original?.title { todo.title = title }
            if draft.day != draft.original?.day || draft.time != draft.original?.time { (todo.day, todo.time) = (draft.day, draft.time) }
            todo.changedAt = now
            book.todos[draft.id] = todo
        } else {
            book.todos[draft.id] = Todo(id: draft.id, title: title, day: draft.day, time: draft.time, createdAt: now, changedAt: now)
        }
        persist()
        return true
    }

    func todo(_ entry: TodoEntry) -> Todo? {
        guard case .todo(let id) = entry.source, let todo = book.todos[id], !todo.isDeleted else { return nil }
        return todo
    }

    func remove(_ id: UUID) {
        guard var todo = book.todos[id], !todo.isDeleted else { return }
        todo.isDeleted = true
        todo.changedAt = now()
        book.todos[id] = todo
        lastRemoval = todo
        persist()
    }

    func undoRemoval() {
        guard let id = lastRemoval?.id, var todo = book.todos[id] else { return }
        lastRemoval = nil
        todo.isDeleted = false
        todo.changedAt = now()
        book.todos[id] = todo
        persist()
    }

    func dismissUndo(_ id: UUID? = nil) {
        if id == nil || lastRemoval?.id == id { lastRemoval = nil }
    }

    // MARK: Routines

    static let nameLimit = 60

    func routines(archived: Bool = false) -> [Routine] {
        book.routines.values.filter { $0.isArchived == archived }.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    var currentRoutine: Routine? {
        let active = routines()
        return active.first { $0.id == selectedRoutine } ?? active.first
    }

    func select(_ id: UUID) { selectedRoutine = id }

    /// The open or next date, and the tick it follows from.
    private func position(_ routine: Routine) -> (due: CalendarDay, latest: RoutineCompletion?) {
        let schedule = routine.schedule
        var latest = book.completions.values
            .filter { $0.routineID == routine.id && $0.isDone && $0.series == schedule.series && $0.due >= schedule.start }
            .max { $0.due < $1.due }
        var due = latest.map { schedule.next(after: $0.due, doneOn: $0.day) } ?? schedule.start
        // Ticked off elsewhere while the schedule was changed here.
        while let done = book.completions[RoutineCompletion.key(routine.id, due: due)], done.isDone {
            latest = done
            due = schedule.next(after: due, doneOn: done.day)
        }
        return (due, latest)
    }

    func due(_ routine: Routine) -> CalendarDay { position(routine).due }

    func nextDates(_ routine: Routine, count: Int = 4) -> [CalendarDay] {
        routine.schedule.dates(from: due(routine), today: today, count: count)
    }

    func routineNameProblem(_ name: String, except id: UUID? = nil) -> NameProblem? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .empty }
        guard let other = book.routines.values.first(where: { $0.id != id && $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) else { return nil }
        return other.isArchived ? .archived : .taken
    }

    private func cleanName(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.nameLimit))
    }

    /// Weekly from today on, until something else is chosen.
    func addRoutine(_ name: String) {
        guard routineNameProblem(name) == nil else { return }
        let now = now(), schedule = Routine.Schedule(rule: .weekly, basis: .fixed, start: CalendarDay(now))
        let routine = Routine(id: UUID(), name: cleanName(name), schedule: schedule, createdAt: now, changedAt: now)
        book.routines[routine.id] = routine
        selectedRoutine = routine.id
        persist()
    }

    func renameRoutine(_ id: UUID, to name: String) {
        guard routineNameProblem(name, except: id) == nil else { return }
        change(id) { $0.name = cleanName(name) }
    }

    func setRule(_ id: UUID, _ rule: RepeatRule) {
        let rule = RepeatRule(unit: rule.unit, count: min(max(rule.count, RepeatRule.counts.lowerBound), RepeatRule.counts.upperBound))
        reschedule(id) { schedule in
            let isStillMonthly = schedule.rule.unit == .month && rule.unit == .month
            if !isStillMonthly { schedule.monthDay = schedule.start.day }
            schedule.rule = rule
        }
    }

    func setBasis(_ id: UUID, _ basis: Routine.Basis) {
        reschedule(id) { $0.basis = basis }
    }

    func setNextDate(_ id: UUID, _ day: CalendarDay) {
        reschedule(id) { schedule in
            guard day != schedule.start else { return }
            schedule.start = day
            schedule.monthDay = day.day
        }
    }

    func setTime(_ id: UUID, _ time: ClockTime?) {
        change(id) { $0.time = time }
    }

    func setPaused(_ id: UUID, _ isPaused: Bool) {
        guard let routine = book.routines[id], routine.isPaused != isPaused else { return }
        if isPaused { return change(id) { $0.schedule.pausedOn = today } }
        let pausedOn = routine.schedule.pausedOn ?? today
        reschedule(id) { schedule in
            schedule.pausedOn = nil
            // What was open before the pause is open again. What would have come during it is not made up for.
            guard schedule.start > pausedOn, schedule.start < today else { return }
            schedule.start = schedule.basis == .fixed ? schedule.regularDate(after: today.adding(days: -1)) : today
        }
    }

    func setArchived(_ id: UUID, _ isArchived: Bool) {
        change(id) { $0.isArchived = isArchived }
    }

    private func change(_ id: UUID, _ edit: (inout Routine) -> Void) {
        guard var routine = book.routines[id] else { return }
        let before = routine
        edit(&routine)
        guard routine != before else { return }
        routine.changedAt = now()
        book.routines[id] = routine
        persist()
    }

    /// Whatever changes the dates counts from the one that is open now. So it stays open.
    private func reschedule(_ id: UUID, _ edit: (inout Routine.Schedule) -> Void) {
        guard let routine = book.routines[id] else { return }
        var schedule = routine.schedule
        schedule.start = due(routine)
        let before = schedule
        edit(&schedule)
        guard schedule != before else { return }
        schedule.series += 1
        change(id) { $0.schedule = schedule }
    }

    // MARK: From other devices

    func adopt(_ todo: Todo) {
        book.todos[todo.id] = todo
        persist()
    }

    func adopt(_ routine: Routine) {
        book.routines[routine.id] = routine
        persist()
    }

    func adopt(_ completion: RoutineCompletion) {
        book.completions[completion.id] = completion
        persist()
    }
}

/// A to-do while it is being written or changed.
struct TodoDraft: Identifiable, Equatable {
    enum Problem: Equatable {
        case empty
        case timeHasPassed
    }

    let id: UUID
    /// As it was typed. In a new one, days and times are read from it.
    var title = ""
    /// What it was before, if it exists already.
    let original: Todo?

    private var startDay: CalendarDay
    /// Written for "today", so it moves along at midnight.
    private var followsToday: Bool
    // What was chosen counts more than what was read, for each of them alone.
    private var chosenDay: CalendarDay?
    private var chosenTime: ClockTime?

    private var reading = TodoPhrases.Reading()
    private var anchors: [String: Date] = [:]
    private var ignored: Set<String> = []
    private var lastRead: Date?

    /// - Parameter today: if known, a draft for today stays one after midnight.
    init(day: CalendarDay, today: CalendarDay? = nil) {
        id = UUID()
        original = nil
        startDay = day
        followsToday = day == today
    }

    init(_ todo: Todo) {
        (id, title, original) = (todo.id, todo.title, todo)
        (startDay, chosenTime, followsToday) = (todo.day, todo.time, false)
    }

    // MARK: Reading

    /// Takes over the days and times in the text. Names that are already stored are never read again.
    mutating func read(at now: Date) {
        guard original == nil else { return }
        lastRead = now
        if followsToday { startDay = max(startDay, CalendarDay(now)) }
        var used: [String: Date] = [:]
        reading = TodoPhrases.read(title, from: chosenDay ?? startDay, ignoring: ignored) { [anchors] phrase in
            let date = anchors[phrase] ?? now
            used[phrase] = date
            return date
        }
        anchors = used
    }

    mutating func write(_ text: String, at now: Date) {
        title = text
        read(at: now)
    }

    /// The parts of the text that are now in the fields. They leave the name when it is saved.
    var passages: [NSRange] { reading.passages.filter(isTaken).map(\.range) }

    private func isTaken(_ passage: TodoPhrases.Passage) -> Bool {
        passage.field == .day ? chosenDay == nil : chosenTime == nil
    }

    var trimmedTitle: String {
        let line = title.components(separatedBy: .newlines).joined(separator: " ")
        return TodoPhrases.strip(line, passages)
    }

    // MARK: Choosing

    /// Setting it replaces the words it was read from, so that they can't bring the old day back.
    var day: CalendarDay {
        get { chosenDay ?? reading.day ?? startDay }
        set {
            take(.day)
            chosenDay = newValue
            readAgain()
        }
    }

    var time: ClockTime? {
        get { chosenTime ?? reading.time }
        set {
            let day = day
            take(.time)
            chosenTime = newValue
            readAgain()
            // "In 30 min" shortly before midnight also meant the day.
            if newValue != nil, self.day != day { chosenDay = day }
            // Nothing else in the text may step in for the time that was removed.
            if newValue == nil, reading.time != nil {
                ignored.formUnion(reading.passages.filter { $0.field == .time }.map(\.phrase))
                readAgain()
            }
        }
    }

    private mutating func readAgain() {
        if let lastRead { read(at: lastRead) }
    }

    /// Takes the words of one field out of the text.
    private mutating func take(_ field: TodoPhrases.Field) {
        let ranges = reading.passages.filter { $0.field == field && isTaken($0) }.map(\.range)
        if !ranges.isEmpty { title = TodoPhrases.strip(title, ranges) }
    }
}

extension RepeatRule {
    /// "Alle 4 Tage", for a fixed weekly rule "Jeden Samstag".
    func title(basis: Routine.Basis, start: CalendarDay) -> String {
        switch (unit, count) {
        case (.day, 1): "Täglich"
        case (.week, 1): basis == .fixed ? "Jeden \(start.weekday)" : "Wöchentlich"
        case (.month, 1): "Monatlich"
        default: "Alle \(count) \(unit.title(count))"
        }
    }
}

extension RepeatRule.Unit {
    func title(_ count: Int) -> String {
        switch self {
        case .day: count == 1 ? "Tag" : "Tage"
        case .week: count == 1 ? "Woche" : "Wochen"
        case .month: count == 1 ? "Monat" : "Monate"
        }
    }
}

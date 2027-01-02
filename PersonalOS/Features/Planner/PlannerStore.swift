import Foundation

/// Which day the planner shows, what the calendar remembers, and all stored days.
@MainActor
@Observable
final class PlannerStore {
    enum Page: Hashable {
        case day(CalendarDay)
        case calendar
    }

    enum MonthContent: String, CaseIterable, Identifiable {
        case blocks
        case todos

        var id: Self { self }
    }

    enum Destination: String, CaseIterable, Identifiable {
        case today
        case tomorrow
        case calendar

        var id: Self { self }
    }

    private(set) var today: CalendarDay
    private(set) var page: Page
    /// A day chosen in the calendar offers the way back and never moves on with the date.
    private(set) var cameFromCalendar = false
    /// The calendar keeps its month and selection while a day is open.
    private(set) var month: CalendarMonth
    private(set) var selectedDay: CalendarDay?
    /// What the calendar's days show. Kept like the month.
    var monthContent = MonthContent.blocks
    /// Drafts and planned days. Merely looked at days are not part of it.
    private(set) var entries: [CalendarDay: DayEntry]
    /// Days whose latest change could not be written yet.
    private(set) var unsavedDays: Set<CalendarDay> = []
    /// How the iPhone carried out the days, as far as it is known here.
    private(set) var runs: [CalendarDay: DayRun]

    /// Called after every change to a stored day.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var stores: [CalendarDay: DayStore] = [:]
    @ObservationIgnored private let archive: any PlanStorage
    @ObservationIgnored private let runArchive: any RunStorage
    @ObservationIgnored private let now: () -> Date

    /// - Parameter samples: days to start with, for previews and tests.
    init(archive: any PlanStorage = PlanArchive.none, runs runArchive: any RunStorage = RunArchive.none, samples: [DayEntry] = [], now: @escaping () -> Date = { .now }) {
        self.archive = archive
        self.runArchive = runArchive
        runs = Dictionary(runArchive.loadAll().map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        self.now = now
        let today = CalendarDay(now())
        self.today = today
        page = .day(today)
        month = CalendarMonth(today)
        entries = archive.load()
        for sample in samples { entries[sample.plan.day] = sample }
    }

    var tomorrow: CalendarDay { today.adding(days: 1) }

    var destination: Destination {
        guard case .day(let day) = page, !cameFromCalendar else { return .calendar }
        return day == today ? .today : .tomorrow
    }

    // MARK: Navigation

    func go(to destination: Destination) {
        switch destination {
        case .today: show(.day(today), fromCalendar: false)
        case .tomorrow: show(.day(tomorrow), fromCalendar: false)
        case .calendar:
            // A second tap leads back to the present, however far away the shown month is.
            if page == .calendar { month = CalendarMonth(today) }
            show(.calendar, fromCalendar: false)
        }
    }

    /// Opens a date chosen in the calendar.
    func open(_ day: CalendarDay) {
        selectedDay = day
        show(.day(day), fromCalendar: true)
    }

    func showMonth(_ month: CalendarMonth) {
        self.month = month
    }

    private func show(_ page: Page, fromCalendar: Bool) {
        if case .day(let day) = self.page, page != self.page {
            stores[day]?.commitRenaming()
            stores[day]?.dismissUndo()
        }
        self.page = page
        cameFromCalendar = fromCalendar
    }

    // MARK: Date changes

    /// Call whenever the date may have changed: at midnight, on return to the app, after travelling.
    func refreshToday() {
        let current = CalendarDay(now())
        guard current != today else { return }
        let previous = today
        today = current
        commitOpenInput()
        for (day, store) in stores { store.isReadOnly = day < current }
        // Unless someone is in the calendar, it opens with the present month.
        if month == CalendarMonth(previous), destination != .calendar { month = CalendarMonth(current) }

        // "Heute" moves on with the date. "Morgen" keeps its date, which is now called "Heute".
        // Explicitly chosen dates and the calendar stay as they are.
        guard case .day(let day) = page, !cameFromCalendar else { return }
        if day == previous || (day != today && day != tomorrow) {
            show(.day(today), fromCalendar: false)
        }
    }

    /// How long until the local day ends.
    var timeUntilMidnight: TimeInterval {
        let now = now()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3600)
        return midnight.timeIntervalSince(now)
    }

    var isTyping: Bool { stores.values.contains { $0.renaming != nil } }

    /// Saves names still being typed with the day they belong to.
    func commitOpenInput() {
        stores.values.forEach { $0.commitRenaming() }
    }

    // MARK: Days

    /// The one store of a day. Looking at a day does not create an entry.
    func store(for day: CalendarDay) -> DayStore {
        if let store = stores[day] { return store }
        let entry = entries[day]
        let store = DayStore(
            plan: entry?.plan ?? .newDay(day),
            mode: entry?.status == .planned ? .overview : .planning
        )
        store.isReadOnly = day < today
        store.run = runs[day]
        store.clock = now
        store.onChange = { [weak self] in self?.save($0) }
        stores[day] = store
        return store
    }

    private func save(_ store: DayStore) {
        let confirmed = store.status == .draft ? entries[store.day]?.confirmedPlan : nil
        // A day that is back to its initial state is no draft any more.
        if store.status == .draft, store.plan.isUntouched, confirmed == nil {
            entries[store.day] = nil
        } else {
            entries[store.day] = DayEntry(status: store.status, plan: store.plan, confirmed: confirmed)
        }
        write(store.day)
        onChange?()
    }

    // MARK: From other devices

    /// A plan that was confirmed elsewhere. A draft on this device stays as it is.
    func adopt(_ plan: DayPlan) {
        let day = plan.day
        if entries[day]?.status == .draft {
            entries[day]?.confirmed = plan
        } else {
            entries[day] = DayEntry(status: .planned, plan: plan)
            stores[day]?.reset(to: plan.items, mode: .overview)
        }
        write(day)
    }

    /// Progress of a day, received from the iPhone.
    func adopt(_ run: DayRun) throws {
        try runArchive.save(run)
        runs[run.day] = run
        stores[run.day]?.run = run
    }

    private func write(_ day: CalendarDay) {
        do {
            if let entry = entries[day] {
                try archive.save(entry)
            } else {
                try archive.remove(day)
            }
            unsavedDays.remove(day)
        } catch {
            unsavedDays.insert(day)
        }
    }

    func retrySaving() {
        unsavedDays.forEach(write)
    }
}

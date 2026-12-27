import Foundation

/// The one state behind the timeline and the full screen runner: which day is carried out and how far it is.
@MainActor
@Observable
final class RunStore {
    /// `nil` if there is nothing to carry out today.
    private(set) var run: DayRun?
    private(set) var today: CalendarDay
    /// The latest step could not be written yet.
    private(set) var isUnsaved = false
    /// Every day that was begun, without the example.
    private(set) var history: [CalendarDay: DayRun]
    /// A newly confirmed plan that has nothing in common with the running day. The user decides.
    private(set) var unclearPlan: DayPlan?
    /// Counts up whenever the current entry should come into view.
    private(set) var showRequests = 0

    /// Called after every saved step.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let archive: any RunStorage
    @ObservationIgnored private let entry: (CalendarDay) -> DayEntry?
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var lastTap: Date?

    /// Taps in quick succession count as one, because the next step's button takes the same place.
    static let tapInterval: TimeInterval = 0.5

    /// - Parameter entry: the stored plan of a day.
    init(archive: any RunStorage = RunArchive.none, now clock: @escaping () -> Date = { .now }, entry: @escaping (CalendarDay) -> DayEntry?) {
        self.archive = archive
        self.entry = entry
        self.clock = clock
        today = CalendarDay(clock())
        history = Dictionary(archive.loadAll().map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        run = archive.loadExample() ?? history.max { $0.key < $1.key }?.value
        refresh()
    }

    // MARK: Which day

    /// Call whenever the date or the plan may have changed: at launch, at midnight, on return to the app.
    func refresh() {
        today = CalendarDay(clock())
        defer { adoptPlan() }
        if let run, staysOpen(run) { return }
        if run?.isExample == true { archive.removeExample() }
        var next = history[today] ?? newRun()
        // Today again after travelling.
        next?.isLeft = false
        // Without a new point in time for an unchanged day.
        if next?.plan != run?.plan || next?.phase != run?.phase { run = next }
    }

    /// A running block stays with its day until it is ended by hand, and so does a pause. A waiting
    /// block of an earlier day stays only while it is still being worked on. It never moves to today.
    private func staysOpen(_ run: DayRun) -> Bool {
        guard !run.isLeft else { return false }
        if run.isActive { return true }
        if case .pause = run.phase { return true }
        // Chosen by the user, so it stays until they close it, also when a real plan arrives meanwhile.
        if run.isExample, run.day == today { return true }
        if run.day == today { return run.hasBegun }
        return CalendarDay(run.changedAt) == today
    }

    private func newRun() -> DayRun? {
        entry(today)?.confirmedPlan.flatMap { DayRun(plan: $0, at: clock()) }
    }

    /// Brings a plan that was changed meanwhile into the day that is being carried out.
    private func adoptPlan() {
        unclearPlan = nil
        guard var changed = run, let plan = entry(changed.day)?.confirmedPlan else { return }
        switch changed.adopt(plan) {
        case .unchanged: break
        case .unclear: unclearPlan = plan
        case .changed:
            run = changed
            // A day that hasn't begun follows its plan and needs no file.
            if changed.hasBegun { save() }
        }
    }

    /// The answer to `unclearPlan`: carry on with the new plan, or keep the day as it is.
    func resolveUnclearPlan(adopt: Bool) {
        guard let plan = unclearPlan, var changed = run else { return }
        if adopt { _ = changed.adopt(plan, evenIfUnclear: true) } else { changed.declinedPlan = plan }
        run = changed
        unclearPlan = nil
        save()
    }

    /// Takes over a day that was carried out before this app was installed again.
    func adopt(_ received: DayRun) throws {
        try archive.save(received)
        history[received.day] = received
        if let run, !run.isExample, run.day == received.day { self.run = received }
        refresh()
    }

    /// An earlier day is still open although a new one has begun.
    var canMoveToToday: Bool {
        guard let run else { return false }
        return !run.isExample && run.day != today && !run.isActive
    }

    /// Leaves an earlier day as it is.
    func moveToToday() {
        guard canMoveToToday, isDeliberate() else { return }
        run?.isLeft = true
        save()
        run = nil
        refresh()
    }

    /// How long until the local day ends.
    var timeUntilMidnight: TimeInterval {
        let now = clock()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3600)
        return midnight.timeIntervalSince(now)
    }

    // MARK: Example

    /// The example never runs beside a real block or pause.
    var canStartExample: Bool {
        guard let run, !run.isExample else { return true }
        if run.isActive { return false }
        if case .pause = run.phase { return false }
        return true
    }

    /// There is a real day to go back to from the example.
    var hasRealDay: Bool { history[today] != nil || newRun() != nil }

    /// Opens the example day, or starts it all over. A real day stays saved as it is. The new run has
    /// its own identity, so that taps meant for the old one reach nothing.
    func startExample() {
        guard canStartExample, isDeliberate() else { return }
        run = DayRun(plan: .example(day: today), isExample: true, at: clock())
        save()
    }

    func closeExample() {
        guard run?.isExample == true, isDeliberate() else { return }
        archive.removeExample()
        run = history.max { $0.key < $1.key }?.value
        refresh()
        onChange?()
    }

    // MARK: Steps

    /// - Returns: whether the step was taken.
    @discardableResult
    func perform(_ step: DayRun.Step) -> Bool { perform(step, at: clock()) }

    private func perform(_ step: DayRun.Step, at date: Date) -> Bool {
        guard isDeliberate(), run?.perform(step, at: date) == true else { return false }
        save()
        return true
    }

    /// A step from outside the app's own pages. It names what it was offered for, so that an old or
    /// repeated tap can never reach another block.
    /// - Parameter tapped: when it was tapped by the device's clock. The time counts up to there.
    @discardableResult
    func perform(_ step: DayRun.Step, for expected: String, tapped: Date = .now) -> Bool {
        guard let run, run.token == expected else { return false }
        return perform(step, at: max(run.changedAt, time(at: tapped)))
    }

    func showCurrentEntry() { showRequests += 1 }

    /// Every tap of a series pushes the end of the series further away.
    private func isDeliberate() -> Bool {
        let now = clock()
        defer { lastTap = now }
        guard let lastTap else { return true }
        return abs(now.timeIntervalSince(lastTap)) >= Self.tapInterval
    }

    private func save() {
        guard let run else { return }
        if !run.isExample { history[run.day] = run }
        defer { onChange?() }
        do {
            try archive.save(run)
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
    }

    func retrySaving() {
        if isUnsaved { save() }
    }

    // MARK: Time

    /// What the app's clock shows when the device's clock shows `date`. They differ only in tests.
    func time(at date: Date) -> Date { date.addingTimeInterval(clockOffset) }
    /// The other way round.
    func deviceTime(at date: Date) -> Date { date.addingTimeInterval(-clockOffset) }

    private var clockOffset: TimeInterval { clock().timeIntervalSince(.now) }
}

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
        run = archive.loadExample() ?? archive.loadLatest()
        refresh()
    }

    // MARK: Which day

    /// Call whenever the date or the plan may have changed: at launch, at midnight, on return to the app.
    func refresh() {
        today = CalendarDay(clock())
        if let run, staysOpen(run) { return }
        if run?.isExample == true { archive.removeExample() }
        var next = archive.load(today) ?? newRun()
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
        if run.day == today { return run.isExample || run.hasBegun }
        return CalendarDay(run.changedAt) == today
    }

    private func newRun() -> DayRun? {
        guard let entry = entry(today), entry.status == .planned else { return nil }
        return DayRun(plan: entry.plan, at: clock())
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

    /// Opens the example day, or starts it all over.
    func startExample() {
        guard run == nil || run?.isExample == true, isDeliberate() else { return }
        run = DayRun(plan: .example(day: today), isExample: true, at: clock())
        save()
    }

    func closeExample() {
        guard run?.isExample == true, isDeliberate() else { return }
        archive.removeExample()
        run = nil
        refresh()
    }

    // MARK: Steps

    /// - Returns: whether the step was taken.
    @discardableResult
    func perform(_ step: DayRun.Step) -> Bool {
        guard isDeliberate(), run?.perform(step, at: clock()) == true else { return false }
        save()
        return true
    }

    /// Every tap of a series pushes the end of the series further away.
    private func isDeliberate() -> Bool {
        let now = clock()
        defer { lastTap = now }
        guard let lastTap else { return true }
        return abs(now.timeIntervalSince(lastTap)) >= Self.tapInterval
    }

    private func save() {
        guard let run else { return }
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

import Foundation

/// When everything in a day is likely to happen. Always worked out anew from the plan and what was
/// carried out, never stored or sent. It only gives orientation and holds nobody back.
struct DayForecast: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        var start: Date
        var end: Date
        /// Over and measured, so no estimate any more.
        var isActual = false
    }

    /// The time an anchor stands for.
    struct Phase: Equatable, Sendable {
        /// What the user has chosen.
        var wish: Date?
        /// When the phase before it is likely to end.
        var earliest: Date?
        /// The later one of the two, or when the phase really began.
        var start: Date?
        /// Something after this anchor has begun already.
        var isPast = false

        /// The wish cannot be kept.
        var isMoved: Bool {
            guard !isPast, let wish, let start else { return false }
            return start > wish
        }

        /// Room between the phase before it and the wish.
        var freeMinutes: Int {
            guard !isPast, let wish, let earliest, wish > earliest else { return 0 }
            return Int(wish.timeIntervalSince(earliest) / 60)
        }
    }

    let day: CalendarDay
    let timeZone: TimeZone
    private(set) var blocks: [UUID: Window] = [:]
    private(set) var anchors: [UUID: Phase] = [:]

    /// - Parameter run: how far the day has come. Whatever is still open then starts now at the earliest.
    init(_ plan: DayPlan, run: DayRun? = nil, at now: Date = .distantPast, in timeZone: TimeZone = .autoupdatingCurrent) {
        day = plan.day
        self.timeZone = timeZone
        // With nothing in common, the run says nothing about this plan.
        let begun = run.flatMap { run in run.hasBegun ? run.combined(with: plan).map { (run, $0) } : nil }
        let items = (begun?.1 ?? plan).items
        let facts = begun?.0
        let isOpen = facts?.goesOn(at: now) ?? true
        let now = facts == nil ? Date.distantPast : now.wholeMinute
        let lastBegun = facts.flatMap { facts in items.lastIndex { facts.start(of: $0.id) != nil } } ?? -1

        // The run keeps what has begun as it was. A wish may still be changed, for a template for example.
        let wishes = Dictionary(plan.items.compactMap(\.anchor).map { ($0.id, $0.start) }, uniquingKeysWith: { first, _ in first })

        /// When the next entry can start. Unknown until the first time.
        var next: Date?
        for (index, item) in items.enumerated() {
            switch item {
            case .anchor(let anchor):
                var phase = Phase(wish: (wishes[anchor.id] ?? anchor.start)?.date(for: day, in: timeZone))
                if index < lastBegun {
                    phase.isPast = true
                    let first = items[(index + 1)...].prefix { !$0.isAnchor }.first { facts?.start(of: $0.id) != nil }
                    phase.start = first.flatMap { facts?.start(of: $0.id)?.wholeMinute }
                } else if isOpen {
                    phase.earliest = next.map { max($0, now) }
                    phase.start = [phase.wish, phase.earliest].compactMap(\.self).max().map { max($0, now) }
                    next = phase.start
                }
                anchors[anchor.id] = phase

            case .block(let block):
                let hasFollower = index + 1 < items.count && !items[index + 1].isAnchor
                if let done = facts?.completion(of: block.id) {
                    blocks[block.id] = Window(start: done.startedAt.wholeMinute, end: done.endedAt.wholeMinute, isActual: true)
                    next = done.endedAt.wholeMinute
                    // The pause only counts while it runs. Afterwards the next block waits for a tap.
                    if let since = facts?.pauseStart(after: block.id) {
                        next = since.wholeMinute.adding(minutes: facts?.pauseMinutes ?? 0)
                    }
                    next = next.map { max($0, now) }
                    continue
                }
                let started = facts?.start(of: block.id)?.wholeMinute
                guard isOpen, let start = started ?? next.map({ max($0, now) }) else {
                    next = nil
                    continue
                }
                let end = max(start.adding(minutes: block.forecastMinutes), now)
                blocks[block.id] = Window(start: start, end: end)
                // Each pause once, and none across an anchor.
                next = hasFollower ? end.adding(minutes: block.pauseAfterMinutes) : end
            }
        }
    }

    // MARK: Texts

    /// "13:00", on the next day "00:30 (+1)".
    func clock(_ date: Date) -> String {
        let start = PhaseStart(date, from: day, in: timeZone)
        return start.daysLater == 0 ? start.time.title : "\(start.time.title) (+\(start.daysLater))"
    }

    /// "ca. 09:00 – 10:30", once it is over "09:02 – 10:31".
    func text(_ window: Window) -> String {
        let start = PhaseStart(window.start, from: day, in: timeZone), end = PhaseStart(window.end, from: day, in: timeZone)
        // Once is enough if both are on the same day.
        let first = start.daysLater == end.daysLater ? start.time.title : clock(window.start)
        return "\(window.isActual ? "" : "ca. ")\(first) – \(clock(window.end))"
    }

    func spoken(_ date: Date) -> String {
        let start = PhaseStart(date, from: day, in: timeZone)
        return "\(start.time.title) Uhr" + (start.daysLater == 0 ? "" : start.daysLater == 1 ? " am Folgetag" : " \(start.daysLater) Tage später")
    }

    func spoken(_ window: Window) -> String {
        "\(window.isActual ? "" : "etwa ")\(spoken(window.start)) bis \(spoken(window.end))"
    }

    /// "45 min", "2 h", "1 h 15 min"
    static func duration(_ minutes: Int) -> String {
        let parts = [(minutes / 60, "h"), (minutes % 60, "min")].filter { $0.0 > 0 }
        return parts.isEmpty ? "0 min" : parts.map { "\($0.0) \($0.1)" }.joined(separator: " ")
    }
}

private extension DayRun {
    /// When a block really began.
    func start(of id: UUID) -> Date? {
        if case .active(id, let watch) = phase { return watch.startedAt }
        return completion(of: id)?.startedAt
    }

    /// Whether what is still open can happen at all. A day that was left behind gets no more times.
    func goesOn(at now: Date) -> Bool {
        guard !isLeft else { return false }
        switch phase {
        case .active, .pause: return true
        case .ready, .finished: return [day, CalendarDay(changedAt)].contains(CalendarDay(now))
        }
    }
}

extension Date {
    /// Times are read off in minutes, so they are also added up in minutes.
    var wholeMinute: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    func adding(minutes: Int) -> Date { addingTimeInterval(Double(minutes) * 60) }
}

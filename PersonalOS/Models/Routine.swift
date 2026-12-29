import Foundation

struct RepeatRule: Codable, Hashable, Sendable {
    enum Unit: String, Codable, CaseIterable, Sendable {
        case day, week, month
    }

    static let counts = 1...999

    var unit: Unit
    var count: Int

    static let daily = RepeatRule(unit: .day, count: 1)
    static let weekly = RepeatRule(unit: .week, count: 1)
    static let biweekly = RepeatRule(unit: .week, count: 2)
}

/// Something that comes back. Stored are only the rule and what was ticked off. Which date is open
/// follows from both, so there is never more than one, on however many devices.
struct Routine: Identifiable, Codable, Hashable, Sendable {
    enum Basis: String, Codable, CaseIterable, Sendable {
        /// The start decides about all dates. Saturdays stay Saturdays.
        case fixed
        /// The next date counts from the day on which it was actually done.
        case completion
    }

    struct Schedule: Codable, Hashable, Sendable {
        var rule: RepeatRule
        var basis: Basis
        /// The first date since the schedule was last changed.
        var start: CalendarDay
        /// The day of the month that is meant, also in months that are too short for it.
        var monthDay: Int
        /// Counts up with every change. What was ticked off before no longer moves the dates.
        var series = 0
        /// Paused as a whole. Nothing is open meanwhile, and nothing passes.
        var pausedOn: CalendarDay?
    }

    let id: UUID
    var name: String
    var schedule: Schedule
    /// With a time the iPhone reminds of the open date, once.
    var time: ClockTime?
    var isArchived = false
    let createdAt: Date
    var changedAt: Date

    var isPaused: Bool { schedule.pausedOn != nil }
    var isActive: Bool { !isPaused && !isArchived }
}

/// One date of a routine that was ticked off, or whose tick was taken back.
struct RoutineCompletion: Identifiable, Codable, Hashable, Sendable {
    let routineID: UUID
    let due: CalendarDay
    var day: CalendarDay
    var at: Date
    var series: Int
    var isDone: Bool
    var changedAt: Date

    var id: String { Self.key(routineID, due: due) }

    /// The same on every device, so that two of them can only ever tick off the same occurrence.
    static func key(_ routine: UUID, due: CalendarDay) -> String { "\(routine.uuidString.lowercased())_\(due.id)" }
}

extension Routine.Schedule {
    init(rule: RepeatRule, basis: Routine.Basis, start: CalendarDay) {
        self.init(rule: rule, basis: basis, start: start, monthDay: start.day)
    }

    /// The date with this number in a fixed series. Always counted from the start, so that a short
    /// month shortens only itself.
    private func date(_ number: Int) -> CalendarDay {
        let steps = number * max(1, rule.count)
        return switch rule.unit {
        case .day: start.adding(days: steps)
        case .week: start.adding(days: steps * 7)
        case .month: start.adding(months: steps, monthDay: monthDay)
        }
    }

    /// The first regular date after a day.
    func regularDate(after day: CalendarDay) -> CalendarDay {
        guard day >= start else { return start }
        let count = max(1, rule.count)
        let passed = switch rule.unit {
        case .day: start.days(until: day) / count
        case .week: start.days(until: day) / (7 * count)
        case .month: ((day.year - start.year) * 12 + day.month - start.month) / count
        }
        var number = max(0, passed - 1)
        while date(number) <= day { number += 1 }
        return date(number)
    }

    /// The date that follows one that was due and has been done.
    func next(after due: CalendarDay, doneOn day: CalendarDay) -> CalendarDay {
        switch basis {
        case .fixed: return regularDate(after: max(due, day))
        case .completion:
            let next = switch rule.unit {
            case .day: day.adding(days: rule.count)
            case .week: day.adding(days: rule.count * 7)
            case .month: day.adding(months: rule.count)
            }
            // Also if it was done long before it was due.
            return max(next, due.adding(days: 1))
        }
    }

    /// The dates within a span, if each is done when it is due. An overdue one counts as done today.
    /// The first is the only binding one unless the schedule is fixed.
    func dates(from due: CalendarDay, today: CalendarDay, in span: ClosedRange<CalendarDay>) -> [CalendarDay] {
        var dates: [CalendarDay] = []
        var day = due
        if day < span.lowerBound {
            // Straight to the span, however far away it is.
            day = next(after: day, doneOn: max(day, today))
            if day < span.lowerBound {
                if basis == .fixed {
                    day = regularDate(after: span.lowerBound.adding(days: -1))
                } else if rule.unit != .month {
                    let step = max(1, rule.count) * (rule.unit == .week ? 7 : 1)
                    day = day.adding(days: (day.days(until: span.lowerBound) + step - 1) / step * step)
                } else {
                    while day < span.lowerBound { day = next(after: day, doneOn: day) }
                }
            }
        }
        while day <= span.upperBound {
            dates.append(day)
            day = next(after: day, doneOn: day == due ? max(due, today) : day)
        }
        return dates
    }

    /// The same, as a number of dates.
    func dates(from due: CalendarDay, today: CalendarDay, count: Int) -> [CalendarDay] {
        var dates = [due]
        while dates.count < count, let last = dates.last { dates.append(next(after: last, doneOn: last == due ? max(due, today) : last)) }
        return dates
    }
}

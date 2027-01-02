import Foundation

/// When a phase is meant to start: a time on the clock, without a date or a time zone, so it also
/// belongs into templates. A day can go on past midnight, hence the days.
struct PhaseStart: Hashable, Comparable, Sendable {
    let time: ClockTime
    /// 0 on the day of the plan, 1 on the one after it.
    let daysLater: Int

    init(_ time: ClockTime, daysLater: Int = 0) {
        self.time = time
        self.daysLater = daysLater
    }

    init(_ date: Date, from day: CalendarDay, in timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(ClockTime(date, in: timeZone), daysLater: max(0, day.days(until: CalendarDay(date, in: timeZone))))
    }

    /// "13:00", on the next day "00:30+1". Also how it is stored.
    var id: String { daysLater == 0 ? time.title : "\(time.title)+\(daysLater)" }

    init?(id: String) {
        let parts = id.split(separator: "+", omittingEmptySubsequences: false)
        guard let first = parts.first, let time = ClockTime(id: String(first)) else { return nil }
        switch parts.count {
        case 1: self.init(time)
        case 2:
            guard let days = Int(parts[1]), (1...7).contains(days) else { return nil }
            self.init(time, daysLater: days)
        default: return nil
        }
    }

    func date(for day: CalendarDay, in timeZone: TimeZone = .autoupdatingCurrent) -> Date {
        day.adding(days: daysLater).date(at: time, in: timeZone)
    }

    /// Hours go on counting after midnight: 24 is 00:00 on the next day.
    var hour: Int { daysLater * 24 + time.hour }

    static func < (lhs: PhaseStart, rhs: PhaseStart) -> Bool { (lhs.hour, lhs.time.minute) < (rhs.hour, rhs.time.minute) }
}

extension PhaseStart: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let start = PhaseStart(id: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a start")
        }
        self = start
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

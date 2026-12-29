import Foundation

/// A time as it stands on the clock, without a time zone: 15:30 stays 15:30 after travelling.
struct ClockTime: Hashable, Comparable, Sendable {
    let hour: Int
    let minute: Int

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    init(_ date: Date, in timeZone: TimeZone = .autoupdatingCurrent) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    /// "15:30". Also how it is stored.
    init?(id: String) {
        let parts = id.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        self.init(hour: parts[0], minute: parts[1])
    }

    var title: String { String(format: "%02d:%02d", hour, minute) }

    static func < (lhs: ClockTime, rhs: ClockTime) -> Bool { (lhs.hour, lhs.minute) < (rhs.hour, rhs.minute) }

    /// What a new reminder starts with: soon today, in the morning on any other day.
    static func suggestion(for day: CalendarDay, now: Date) -> ClockTime {
        guard day == CalendarDay(now) else { return ClockTime(hour: 9, minute: 0) }
        let time = ClockTime(now), minutes = (time.hour * 60 + time.minute + 59) / 30 * 30
        return minutes < 24 * 60 ? ClockTime(hour: minutes / 60, minute: minutes % 60) : ClockTime(hour: 23, minute: 59)
    }
}

extension ClockTime: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let time = ClockTime(id: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a time")
        }
        self = time
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(title)
    }
}

extension CalendarDay {
    /// The real point in time. A time that is skipped when the clocks change moves on by the gap.
    func date(at time: ClockTime, in timeZone: TimeZone = .autoupdatingCurrent) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        return calendar.date(from: parts) ?? .distantPast
    }
}

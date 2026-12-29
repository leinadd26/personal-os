import Foundation

/// A day in the user's calendar, independent of time and time zone.
/// Plans belong to such a day, so travelling or daylight saving time never moves them.
struct CalendarDay: Hashable, Comparable, Sendable, Identifiable {
    let year: Int
    let month: Int
    let day: Int

    /// "2026-12-26". Also the file name of the plan.
    var id: String { String(format: "%04d-%02d-%02d", year, month, day) }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The local day at a point in time.
    init(_ date: Date, in timeZone: TimeZone = .autoupdatingCurrent) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    init?(id: String) {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
        // Rejects days that do not exist, such as 2026-02-30.
        guard CalendarDay(reference, in: .gmt) == self else { return nil }
    }

    static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    func adding(days: Int) -> CalendarDay {
        let date = Calendar.reference.date(byAdding: .day, value: days, to: reference) ?? reference
        return CalendarDay(date, in: .gmt)
    }

    /// The same day some months on. A month that is too short ends the date on its last day.
    /// - Parameter monthDay: the day that is actually meant, if this one was cut short already.
    func adding(months: Int, monthDay: Int? = nil) -> CalendarDay {
        let month = CalendarMonth(self).adding(months: months)
        return CalendarDay(year: month.year, month: month.month, day: min(monthDay ?? day, month.length))
    }

    /// How many days `other` is ahead.
    func days(until other: CalendarDay) -> Int {
        Calendar.reference.dateComponents([.day], from: reference, to: other.reference).day ?? 0
    }

    /// Noon in Greenwich: only for calculating and formatting, never a real point in time.
    fileprivate var reference: Date {
        Calendar.reference.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    /// Monday is 0.
    var weekdayIndex: Int {
        (Calendar.reference.component(.weekday, from: reference) + 5) % 7
    }

    // MARK: Texts

    private static let style = Date.FormatStyle(
        locale: Locale(identifier: "de_DE"),
        calendar: .reference,
        timeZone: .gmt
    )

    /// "Samstag, 26. Dezember"
    var title: String { reference.formatted(Self.style.weekday(.wide).day().month(.wide)) }
    /// "Samstag, 26. Dezember 2026"
    var fullTitle: String { reference.formatted(Self.style.weekday(.wide).day().month(.wide).year()) }
    /// "Samstag"
    var weekday: String { reference.formatted(Self.style.weekday(.wide)) }

    /// "26. Dez."
    var shortTitle: String { reference.formatted(Self.style.day().month(.abbreviated)) }
    /// "Sa"
    var shortWeekday: String { CalendarMonth.weekdayTitles[weekdayIndex] }
    /// "Dez."
    var shortMonth: String { reference.formatted(Self.style.month(.abbreviated)) }

    fileprivate var monthTitle: String { reference.formatted(Self.style.month(.wide).year()) }
}

extension CalendarDay: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let day = CalendarDay(id: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day")
        }
        self = day
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

struct CalendarMonth: Hashable, Sendable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init(_ day: CalendarDay) {
        self.init(year: day.year, month: day.month)
    }

    var firstDay: CalendarDay { CalendarDay(year: year, month: month, day: 1) }

    func adding(months: Int) -> CalendarMonth {
        let index = year * 12 + (month - 1) + months
        return CalendarMonth(year: index / 12, month: index % 12 + 1)
    }

    var length: Int { adding(months: 1).firstDay.adding(days: -1).day }

    var days: [CalendarDay] {
        (1...length).map { CalendarDay(year: year, month: month, day: $0) }
    }

    /// Weeks from Monday to Sunday. Places outside the month are `nil`.
    var weeks: [[CalendarDay?]] {
        var cells: [CalendarDay?] = Array(repeating: nil, count: firstDay.weekdayIndex)
        cells += days.map(Optional.some)
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    /// "Dezember 2026"
    var title: String { firstDay.monthTitle }

    static let weekdayTitles = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
}

private extension Calendar {
    static let reference: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}

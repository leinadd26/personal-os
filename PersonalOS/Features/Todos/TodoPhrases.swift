import Foundation

/// Days and times found in what was typed: "morgen um 10 Uhr", "in 30 min", "Samstag".
/// Works on the device alone. What could mean several things is left as it is.
struct TodoPhrases {
    enum Field: Sendable { case day, time }

    struct Passage: Equatable, Sendable {
        let field: Field
        /// In UTF-16, as text views count.
        let range: NSRange
        /// The words themselves, to recognise them after the next keystroke.
        let phrase: String
    }

    struct Reading: Equatable, Sendable {
        var passages: [Passage] = []
        var day: CalendarDay?
        var time: ClockTime?
    }

    /// - Parameters:
    ///   - start: the day that counts without any other.
    ///   - ignoring: phrases that were turned down.
    ///   - anchor: when a phrase was first complete. "In 30 min" counts from then on, not from every later look.
    static func read(_ text: String, from start: CalendarDay, ignoring: Set<String> = [], anchor: (String) -> Date) -> Reading {
        withoutActuallyEscaping(anchor) { anchor in
            var phrases = TodoPhrases(text: text, start: start, ignoring: ignoring, anchor: anchor)
            return phrases.read()
        }
    }

    // MARK: State

    private struct Clock {
        var range: NSRange
        /// Minutes since midnight, or from now on.
        var minutes: Int
        var isRelative = false
        /// Said without the half of the day: "halb drei".
        var isLoose = false
        var part: String?
    }

    private struct Day {
        let range: NSRange
        let day: CalendarDay
        /// A weekday that is today.
        var isTodaysWeekday = false
    }

    private let text: NSString
    private let start: CalendarDay
    private let ignoring: Set<String>
    private let anchor: (String) -> Date
    /// The text without what has been understood, at the same length.
    private var rest: NSString
    private var clocks: [Clock] = []
    private var days: [Day] = []
    private var isUnclear = false
    private var hint: String?

    private init(text: String, start: CalendarDay, ignoring: Set<String>, anchor: @escaping (String) -> Date) {
        self.text = text as NSString
        self.start = start
        self.ignoring = ignoring
        self.anchor = anchor
        rest = self.text
    }

    private func phrase(_ range: NSRange) -> String { text.substring(with: range).lowercased() }

    private mutating func cover(_ range: NSRange) {
        rest = rest.replacingCharacters(in: range, with: String(repeating: "\u{1}", count: range.length)) as NSString
    }

    private mutating func add(_ clock: Clock) {
        if !ignoring.contains(phrase(clock.range)) { clocks.append(clock) }
        cover(clock.range)
    }

    private mutating func add(_ day: Day) {
        if !ignoring.contains(phrase(day.range)) { days.append(day) }
        cover(day.range)
    }

    // MARK: Reading

    private mutating func read() -> Reading {
        readRelativeTimes()
        for (kind, pattern) in Pattern.clocks {
            for match in matches(pattern) where isFree(match.range) { readClock(kind, match) }
        }
        readDates()
        readWeekdays()
        readNearDays()
        if hint == nil { hint = first(Pattern.partAfterDay, in: text)?.text(1) }
        return resolve()
    }

    private mutating func readRelativeTimes() {
        for match in matches(Pattern.relativeTime) where isFree(match.range) {
            var minutes = 0.0
            if let share = match.text(1)?.lowercased() {
                minutes = share.hasPrefix("h") ? 30 : share.hasPrefix("d") ? 45 : 15
            } else if let hours = match.text(2).flatMap(Self.amount) {
                minutes = hours * 60 + Double(match.text(3).flatMap(Self.number) ?? 0)
            } else if let amount = match.text(4).flatMap(Self.amount) {
                minutes = amount
            }
            let rounded = Int(minutes.rounded())
            if (1...72 * 60).contains(rounded) {
                add(Clock(range: match.range, minutes: rounded, isRelative: true))
            } else {
                cover(match.range)
            }
        }
    }

    private mutating func readClock(_ kind: Pattern.Kind, _ match: Match) {
        var range = match.range
        var clock = Clock(range: range, minutes: 0)
        switch kind {
        case .minutesBeside:
            guard let minutes = match.text(1).flatMap(Self.number), minutes < 30, let hour = match.text(4).flatMap(Self.number) else { return }
            let isAfter = match.text(2)?.lowercased() == "nach"
            clock.minutes = (hour * 60 - (match.text(3) == nil ? 0 : 30) + (isAfter ? minutes : -minutes) + 1440) % 1440
            clock.isLoose = hour <= 12
        case .half:
            guard let word = match.text(1)?.lowercased(), let hour = match.text(2).flatMap(Self.number) else { return }
            let shift = word == "halb" ? -30 : word.hasSuffix("nach") ? 15 : -15
            clock.minutes = (hour * 60 + shift + 1440) % 1440
            clock.isLoose = hour <= 12
        case .digits:
            guard let hour = match.text(1).flatMap(Int.init), let minute = match.text(2).flatMap(Int.init) else { return }
            clock.minutes = hour * 60 + minute
        case .hour:
            guard let hour = match.text(1).flatMap(Self.number) else { return }
            clock.minutes = hour * 60
            if let digits = match.text(2), let minute = Self.number(digits) {
                // "um 12 Uhr 2 Flaschen kaufen" is about bottles, "8 Uhr 05" about minutes.
                let isAlone = first(Pattern.endOfTime, in: rest.substring(from: NSMaxRange(range)) as NSString) != nil
                let isDigit = digits.first?.isNumber == true
                if minute < 60, (isDigit && digits.count == 2 && digits.hasPrefix("0")) || (isAlone && (minute >= 10 || !isDigit)) {
                    clock.minutes += minute
                } else if minute >= 60 || minute < 10 {
                    let shorter = rest.substring(with: NSRange(location: range.location, length: match.ranges[2].location - range.location))
                    range.length = (shorter.trimmingTrailingSpaces as NSString).length
                } else {
                    isUnclear = true
                    return cover(range)
                }
            }
        case .bareHour:
            guard let word = match.text(1), word.lowercased() != "ein", let hour = Self.number(word) else { return }
            clock.minutes = hour * 60
            clock.isLoose = hour <= 12 && !word.hasPrefix("0")
        }

        let before = rest.substring(to: range.location) as NSString
        let after = rest.substring(from: NSMaxRange(range)) as NSString
        if first(Pattern.nounBefore, in: before) != nil || (kind != .minutesBeside && first(Pattern.limitBefore, in: before) != nil) {
            return cover(range)
        }
        if first(Pattern.otherBefore, in: before) != nil || first(Pattern.otherAfter, in: after) != nil {
            isUnclear = true
            return cover(range)
        }
        if let part = first(Pattern.partAfter, in: after) {
            clock.part = part.text(1)
            range.length += part.range.length
        }
        if let lead = first(Pattern.lead, in: before), lead.range.length > 0 {
            range.location -= lead.range.length
            range.length += lead.range.length
            clock.part = clock.part ?? lead.text(1)
        }
        clock.range = range
        add(clock)
    }

    private mutating func readDates() {
        for match in matches(Pattern.date) where isFree(match.range) {
            if first(Pattern.nounBefore, in: rest.substring(to: match.range.location) as NSString) != nil {
                cover(match.range)
                continue
            }
            let month = match.text(2).flatMap(Int.init) ?? match.text(4).flatMap { Words.month($0) }
            guard let day = match.text(1).flatMap(Int.init), let month, (1...12).contains(month) else { continue }
            func date(_ year: Int) -> CalendarDay? { CalendarDay(id: String(format: "%04d-%02d-%02d", year, month, day)) }
            let today = CalendarDay(anchor(phrase(match.range)))
            let found: CalendarDay? = if let year = (match.text(3) ?? match.text(5)).flatMap(Int.init) {
                date(year < 100 ? 2000 + year : year)
            } else {
                // The next one. 29 February can take eight years.
                (0...8).lazy.compactMap { date(today.year + $0) }.first { $0 >= today }
            }
            guard let found else { continue }
            if found >= today { add(Day(range: match.range, day: found)) } else { cover(match.range) }
        }
    }

    private mutating func readWeekdays() {
        for match in matches(Pattern.weekday) where isFree(match.range) {
            if let part = match.text(3) {
                // "Samstagabend" only gives up its evening to a time.
                guard !clocks.isEmpty else { continue }
                hint = part
            }
            guard let index = (match.text(2) ?? match.text(4)).flatMap(Words.weekday) else { continue }
            let today = CalendarDay(anchor(phrase(match.range)))
            var distance = (index - today.weekdayIndex + 7) % 7
            if distance == 0, match.text(1) != nil { distance = 7 }
            add(Day(range: match.range, day: today.adding(days: distance), isTodaysWeekday: distance == 0))
        }
    }

    private mutating func readNearDays() {
        for match in matches(Pattern.daysAhead) where isFree(match.range) {
            guard let word = match.text(1), let unit = match.text(2)?.lowercased() else { continue }
            guard let count = ["einem", "einer"].contains(word.lowercased()) ? 1 : Self.number(word) else { continue }
            let today = CalendarDay(anchor(phrase(match.range)))
            add(Day(range: match.range, day: today.adding(days: unit.hasPrefix("t") ? count : 7 * count)))
        }
        for match in matches(Pattern.nearDay) where isFree(match.range) {
            guard let distance = match.text(1).flatMap({ ["heute": 0, "morgen": 1, "übermorgen": 2][$0.lowercased()] }) else { continue }
            add(Day(range: match.range, day: CalendarDay(anchor(phrase(match.range))).adding(days: distance)))
        }
    }

    // MARK: Meaning

    private func resolve() -> Reading {
        var reading = Reading()
        let day = days.allSatisfy { $0.day == days[0].day } ? days.first : nil
        if let day {
            reading.day = day.day
            reading.passages = days.map { Passage(field: .day, range: $0.range, phrase: phrase($0.range)) }
        }
        guard !clocks.isEmpty, !isUnclear else { return reading }
        let results = clocks.map { resolve($0, on: reading.day ?? start) }
        // Several times are no choice to make in silence.
        guard let result = results[0], results.allSatisfy({ $0?.time == result.time && $0?.day == result.day }) else { return reading }
        reading.time = result.time
        reading.day = result.day ?? reading.day
        reading.passages += clocks.map { Passage(field: .time, range: $0.range, phrase: phrase($0.range)) }
        if let day, day.isTodaysWeekday, day.day.date(at: result.time) <= anchor(phrase(day.range)) {
            reading.day = day.day.adding(days: 7)
        }
        return reading
    }

    private func resolve(_ clock: Clock, on day: CalendarDay) -> (time: ClockTime, day: CalendarDay?)? {
        let now = anchor(phrase(clock.range))
        if clock.isRelative {
            guard days.isEmpty else { return nil }
            let minute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
            let moment = minute.addingTimeInterval(Double(clock.minutes) * 60)
            return (ClockTime(moment), CalendarDay(moment))
        }
        var minutes = clock.minutes
        /// On a clock with hands.
        let hands = minutes % 720
        let part = (clock.part ?? hint ?? "").lowercased()
        if !part.isEmpty, minutes < 13 * 60 {
            if part.contains("nachmittag") {
                guard hands < 7 * 60 else { return nil }
                minutes = hands + 720
            } else if part.contains("vormittag") || part.contains("morgen") || part.contains("früh") {
                guard minutes < 720 else { return nil }
            } else if part.contains("mittag") {
                if hands < 3 * 60 { minutes = hands + 720 } else if hands < 11 * 60 { return nil }
            } else if part.contains("abend") {
                guard hands >= 5 * 60 else { return nil }
                minutes = hands + 720
            } else if part.contains("nacht") {
                if hands >= 10 * 60 { minutes = hands + 720 } else if hands >= 6 * 60 || minutes >= 720 { return nil }
            }
        } else if clock.isLoose {
            // The next time the hands stand like that. On other days, the one that people are awake for.
            let current = ClockTime(now)
            let isFirstHalf = day == CalendarDay(now) ? hands > current.hour * 60 + current.minute : hands >= 7 * 60
            minutes = isFirstHalf ? hands : hands + 720
        }
        return (ClockTime(hour: minutes / 60, minute: minutes % 60), nil)
    }

    // MARK: Without the passages

    /// Takes the passages out, with the spaces and commas they leave behind. Everything else stays.
    static func strip(_ text: String, _ ranges: [NSRange]) -> String {
        guard !ranges.isEmpty else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let source = text as NSString
        let separators = CharacterSet(charactersIn: ",;:–-").union(.whitespaces)
        var result = "", position = 0
        for range in ranges.sorted(by: { $0.location < $1.location }) + [NSRange(location: source.length, length: 0)] {
            var piece = source.substring(with: NSRange(location: position, length: max(0, range.location - position)))
            if position > 0 {
                piece = String(piece.drop { $0.isWhitespace })
                if result.isEmpty {
                    piece = String(piece.drop { $0.unicodeScalars.allSatisfy(separators.contains) })
                } else if range.location == source.length, piece.allSatisfy({ ".,;: ".contains($0) }) {
                    piece = ""
                } else if let first = piece.first, !",.;:!?)".contains(first) {
                    result += " "
                }
                if piece.hasPrefix(","), result.hasSuffix(",") { result.removeLast() }
            }
            result = (result + piece).trimmingTrailingSpaces
            position = NSMaxRange(range)
        }
        result = result.replacingOccurrences(of: "()", with: "")
        while let last = result.unicodeScalars.last, separators.contains(last) { result.unicodeScalars.removeLast() }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Words

    private static func number(_ word: String) -> Int? { Int(word) ?? Words.numbers[word.lowercased()] }

    private static func amount(_ word: String) -> Double? {
        let word = word.lowercased()
        if let value = Double(word.replacingOccurrences(of: ",", with: ".")) { return value }
        return ["einer": 1, "einem": 1, "eine": 1, "anderthalb": 1.5, "eineinhalb": 1.5, "zweieinhalb": 2.5][word] ?? Words.numbers[word].map(Double.init)
    }

    // MARK: Matching

    private struct Match {
        let source: NSString
        let ranges: [NSRange]
        var range: NSRange { ranges[0] }
        func text(_ group: Int) -> String? { ranges[group].location == NSNotFound ? nil : source.substring(with: ranges[group]) }
    }

    private func matches(_ pattern: NSRegularExpression) -> [Match] {
        let source = rest
        return pattern.matches(in: source as String, range: NSRange(location: 0, length: source.length)).map { result in
            Match(source: source, ranges: (0..<result.numberOfRanges).map { result.range(at: $0) })
        }
    }

    private func isFree(_ range: NSRange) -> Bool { !rest.substring(with: range).contains("\u{1}") }

    private func first(_ pattern: NSRegularExpression, in source: NSString) -> Match? {
        pattern.firstMatch(in: source as String, range: NSRange(location: 0, length: source.length)).map { result in
            Match(source: source, ranges: (0..<result.numberOfRanges).map { result.range(at: $0) })
        }
    }
}

private extension String {
    var trimmingTrailingSpaces: String {
        var text = self
        while text.last?.isWhitespace == true { text.removeLast() }
        return text
    }
}

private enum Words {
    /// "null" to "neunundfünfzig".
    static let numbers: [String: Int] = {
        let small = ["null", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"]
        let tens = ["zwanzig", "dreißig", "vierzig", "fünfzig"]
        var numbers = ["ein": 1]
        for value in 0..<60 {
            let word = if value < 20 {
                small[value]
            } else if value % 10 == 0 {
                tens[value / 10 - 2]
            } else {
                (value % 10 == 1 ? "ein" : small[value % 10]) + "und" + tens[value / 10 - 2]
            }
            numbers[word] = value
            numbers[word.replacingOccurrences(of: "ß", with: "ss")] = value
        }
        return numbers
    }()

    /// For patterns, the longest first.
    static func numbers(upTo limit: Int) -> String {
        numbers.filter { $0.value <= limit }.keys.sorted { ($1.count, $0) < ($0.count, $1) }.joined(separator: "|")
    }

    static let weekdays = ["montag": 0, "dienstag": 1, "mittwoch": 2, "donnerstag": 3, "freitag": 4, "samstag": 5, "sonnabend": 5, "sonntag": 6]
    static func weekday(_ word: String) -> Int? {
        weekdays[word.lowercased()] ?? ["mo": 0, "di": 1, "mi": 2, "do": 3, "fr": 4, "sa": 5, "so": 6][word.lowercased()]
    }

    static let months = [
        ["januar", "jänner", "jan"], ["februar", "feb"], ["märz", "mär", "mrz"], ["april", "apr"], ["mai"], ["juni", "jun"],
        ["juli", "jul"], ["august", "aug"], ["september", "sept", "sep"], ["oktober", "okt"], ["november", "nov"], ["dezember", "dez"],
    ]
    static func month(_ word: String) -> Int? { months.firstIndex { $0.contains(word.lowercased()) }.map { $0 + 1 } }
}

private enum Pattern {
    enum Kind { case minutesBeside, half, digits, hour, bareHour }

    private static func make(_ pattern: String, ignoresCase: Bool = true) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: ignoresCase ? .caseInsensitive : [])
        } catch {
            preconditionFailure("Not a pattern: \(pattern)")
        }
    }

    // Letters and digits, also with umlauts, belong to the same word.
    private static let from = #"(?<![\p{L}\p{N}])"#
    private static let to = #"(?![\p{L}\p{N}])"#
    private static let hour = #"(?:[01]?\d|2[0-3]|"# + Words.numbers(upTo: 23) + ")"
    private static let number = #"(?:\d{1,3}|"# + Words.numbers(upTo: 59) + ")"
    private static let weekdays = Words.weekdays.keys.sorted().joined(separator: "|")
    private static let shortDays = "mo|di|mi|do|fr|sa|so"
    private static let months = Words.months.flatMap(\.self).joined(separator: "|")
    private static let parts = "früh|vormittag|mittag|nachmittag|abend|nacht"
    private static let adverbs = "morgens|vormittags|mittags|nachmittags|abends|nachts"
    private static let phrases = #"am\s+(?:morgen|vormittag|mittag|nachmittag|abend)|in\s+der\s+(?:früh|nacht)"#
    /// "um 12 Euro" is no time.
    private static let units = "euro|eur|€|cent|%|prozent|grad|°|punkte?n?|stück|flaschen?|packungen?|kisten?|dosen?|gläser|personen|leute|kinder|karten|seiten|plätze|tische?|kg|kilo|gramm|g|liter|l|m|km|cm|mm|meter|kilometer|jahre?|tagen?|wochen?|monate?|stunden?|minuten?|min|std|h|mal|x|uhr"
    /// Neither is "Psalm 12:15".
    private static let nouns = #"kapitel|seiten?|version|nummer|nr\.?|aufgaben?|übung(?:en)?|teil|punkt|abschnitt|lektion|folge|staffel|zimmer|raum|haus|gleis|linie|psalm|vers|band|heft|blatt|modul|level|größe|artikel|paragraph|§|ios"#

    static let nounBefore = make("\(from)(?:\(nouns))\\s*$")
    /// "nach 12 Uhr" leaves open when.
    static let limitBefore = make("\(from)(?:vor|nach|seit|von)\\s+$")
    static let otherBefore = make("\(from)\(hour)(?:[:.]\\d{2})?(?:\\s*uhr)?\\s*(?:-|–|bis|oder|und|/)\\s*(?:um\\s+)?$")
    static let otherAfter = make("^\\s*(?:-|–|bis|oder|/)\\s*(?:um\\s+)?\(number)\\s*$")
    static let partAfter = make("^\\s+(\(adverbs)|früh|\(phrases))\(to)")
    static let partAfterDay = make("(?<=(?:heute|morgen|übermorgen|\(weekdays))\\s)(\(parts))\(to)")
    static let lead = make("(?:\(from)(\(adverbs)|früh|\(phrases)|(?<=\(from)(?:heute|morgen|übermorgen|\(weekdays))\\s)(?:\(parts)))\\s+)?"
        + "(?:\(from)(?:(?:spätestens\\s+)?(?:bis\\s+|ab\\s+)?um|spätestens|gegen|ab|bis)\\s+(?:ca\\.?\\s+)?)?$")
    /// Minutes can only be followed by the end, another passage, or the verb at the end.
    static let endOfTime = make("^\\s*(?:$|[,;.!?)\\u0001]|(?:\(adverbs)|früh|\(phrases)|heute|morgen|übermorgen|am|\(weekdays))\(to)|\\p{Ll}+n\\s*$)", ignoresCase: false)

    private static let amount = #"\d{1,3}(?:[.,]\d)?|einer|einem|eine|anderthalb|eineinhalb|zweieinhalb|"# + Words.numbers(upTo: 59)
    static let relativeTime = make("\(from)in\\s+(?:ca\\.?\\s+|etwa\\s+)?(?:(?:einer\\s+)?(halben?|dreiviertel|viertel)\\s*stunde"
        + "|(\(amount))\\s*(?:stunden?|std\\.?|h)(?:\\s*(?:und\\s+)?(\(number))\\s*(?:minuten?|min\\.?))?"
        + "|(\(amount))\\s*(?:minuten?|min\\.?))\(to)")

    static let clocks: [(Kind, NSRegularExpression)] = [
        (.minutesBeside, make("(?<=\(from)um\\s)(\(number))\\s*(?:minuten?\\s+|min\\.?\\s+)?(nach|vor)\\s+(halb\\s+)?(\(hour))(?:\\s*uhr)?\(to)")),
        (.half, make("\(from)(halb|dreiviertel|viertel\\s+(?:nach|vor))\\s+(\(hour))(?:\\s*uhr)?\(to)")),
        (.digits, make("(?<![\\p{L}\\p{N}:.,])([01]?\\d|2[0-3])[:.]([0-5]\\d)\\s*uhr\(to)")),
        (.digits, make("(?<![\\p{L}\\p{N}:.,])([01]?\\d|2[0-3]):([0-5]\\d)(?![\\p{L}\\p{N}:]|[.,]\\d|\\s*(?:h|std|stunden?|min|minuten|sek|sekunden)\(to))")),
        (.digits, make("(?<=\(from)um\\s)([01]?\\d|2[0-3])\\.([0-5]\\d)(?![\\p{L}\\p{N}:]|[.,]\\d|\\s*(?:\(units))\(to))")),
        (.hour, make("(?<![\\p{L}\\p{N}:.,])(\(hour))\\s*uhr(?:\\s+(\\d{1,2}|\(Words.numbers(upTo: 59))))?\(to)")),
        (.bareHour, make("(?<=\(from)um\\s)(\(hour))(?![\\p{L}\\p{N}:]|[.,]\\d|\\.\\s*(?:\(months))\(to)|\\s*(?:\(units))\(to))")),
    ]

    static let date = make("\(from)(?:(?:bis\\s+zum|bis|zum|am)\\s+)?(?:(?:\(weekdays)|(?:\(shortDays))\\.?)(?:\\s*,)?\\s+(?:den\\s+|dem\\s+)?)?"
        + "(\\d{1,2})\\.\\s*(?:(\\d{1,2})(?:\\.(\\d{4}|\\d{2})?(?!\\d)|(?![\\p{L}\\p{N}.:,])(?<=am\\s\\S{3,5}))|(\(months))\(to)\\.?(?:\\s+(\\d{4})\(to))?)")

    /// "Jeden Samstag" is no single day, "für morgen" not the day it is due.
    private static let others = ["guten", "jeden", "jede", "jeder", "für", "von", "vom", "seit", "auf", "letzten", "letzter", "vergangenen", "immer", "gestern"].map { $0 + "\\s" }.joined(separator: "|")
    static let weekday = make("\(from)(?<!\(others))(?:(?:bis|am)\\s+)?(?:(nächsten?|kommenden?)\\s+|diesen\\s+)?"
        + "(?:(\(weekdays))(\(parts)|morgen)?|(?<=\(from)(?:am|bis)\\s)(\(shortDays))\\.?)\(to)")
    static let daysAhead = make("\(from)in\\s+(einem|einer|\\d{1,3}|\(Words.numbers(upTo: 59)))\\s+(tag(?:en)?|wochen?)\(to)")
    static let nearDay = make("\(from)(?<!\(others)|am\\s)(?:bis\\s+|ab\\s+)?(heute|übermorgen|morgen)\(to)")
}

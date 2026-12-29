import Foundation
import Testing
@testable import PersonalOS

private func day(_ id: String) -> CalendarDay { CalendarDay(id: id)! }
private func moment(_ id: String, _ time: String) -> Date { day(id).date(at: ClockTime(id: time)!) }

/// Always Tuesday, 29 December 2026, 10:26.
struct TodoPhraseTests {
    private static let now = moment("2026-12-29", "10:26").addingTimeInterval(40)

    /// Text, then what remains, the day and the time.
    private static let cases: [(String, String)] = [
        ("Geschirrspüler 12:00", "Geschirrspüler|-|12:00"),
        ("Friseur anrufen morgen um 10 Uhr", "Friseur anrufen|2026-12-30|10:00"),
        ("Wäsche aufhängen in 30 min", "Wäsche aufhängen|2026-12-29|10:56"),
        ("Staubsaugen Samstag", "Staubsaugen|2027-01-02|-"),
        ("2 Flaschen kaufen", "2 Flaschen kaufen|-|-"),
        ("Kapitel 12", "Kapitel 12|-|-"),
        ("Test 12:", "Test 12:|-|-"),
        ("Test 25:70", "Test 25:70|-|-"),
        ("A 12 Uhr", "A|-|12:00"),
        ("A 12uhr", "A|-|12:00"),
        ("A um 12", "A|-|12:00"),
        ("A um zwölf Uhr", "A|-|12:00"),
        ("A 12:00", "A|-|12:00"),
        ("A 12.00 Uhr", "A|-|12:00"),
        ("A UM 12 UHR", "A|-|12:00"),
        ("A zwölf uhr", "A|-|12:00"),
        ("A 8:05", "A|-|08:05"),
        ("A 08:05 Uhr", "A|-|08:05"),
        ("A 8 Uhr 05", "A|-|08:05"),
        ("A um 8.05", "A|-|08:05"),
        ("A 8 Uhr 5", "A 5|-|08:00"),
        ("A acht Uhr fünf", "A|-|08:05"),
        ("A halb drei nachmittags", "A|-|14:30"),
        ("A Viertel nach zwei nachmittags", "A|-|14:15"),
        ("A Viertel vor drei nachmittags", "A|-|14:45"),
        ("A halb drei", "A|-|14:30"),
        ("A halb elf", "A|-|10:30"),
        ("A dreiviertel drei", "A|-|14:45"),
        ("A in 20 Minuten", "A|2026-12-29|10:46"),
        ("A in 20 min", "A|2026-12-29|10:46"),
        ("A in einer halben Stunde", "A|2026-12-29|10:56"),
        ("A in 1 h 15 min", "A|2026-12-29|11:41"),
        ("A in zwei Stunden", "A|2026-12-29|12:26"),
        ("A in 1,5 h", "A|2026-12-29|11:56"),
        ("A in einer Viertelstunde", "A|2026-12-29|10:41"),
        ("A in 14 h", "A|2026-12-30|00:26"),
        ("Morgen um 12 Uhr Wäsche aufhängen", "Wäsche aufhängen|2026-12-30|12:00"),
        ("Um 12 Uhr 2 Flaschen kaufen", "2 Flaschen kaufen|-|12:00"),
        ("Friseur um 12 Uhr anrufen", "Friseur anrufen|-|12:00"),
        ("Kapitel 12 lesen", "Kapitel 12 lesen|-|-"),
        ("Um 12 Uhr 10 Flaschen kaufen", "Um 12 Uhr 10 Flaschen kaufen|-|-"),
        ("Oma um 18 Uhr 30 anrufen", "Oma anrufen|-|18:30"),
        ("Oma 18 Uhr dreißig", "Oma|-|18:30"),
        ("Kino heute Abend um 8", "Kino|2026-12-29|20:00"),
        ("Kino morgen Abend um halb 9", "Kino|2026-12-30|20:30"),
        ("Müll morgen früh um 7", "Müll|2026-12-30|07:00"),
        ("Müll morgen früh", "Müll früh|2026-12-30|-"),
        ("Kino Samstagabend um 8", "Kino|2027-01-02|20:00"),
        ("Kino Samstagabend", "Kino Samstagabend|-|-"),
        ("Guten Morgen Karte", "Guten Morgen Karte|-|-"),
        ("Jeden Samstag saugen", "Jeden Samstag saugen|-|-"),
        ("Essen für morgen vorbereiten", "Essen für morgen vorbereiten|-|-"),
        ("Brot 2.50", "Brot 2.50|-|-"),
        ("Brot 12.30", "Brot 12.30|-|-"),
        ("Brot 2,50 €", "Brot 2,50 €|-|-"),
        ("Preis um 12 Euro senken", "Preis um 12 Euro senken|-|-"),
        ("Preis um 8.05 Euro senken", "Preis um 8.05 Euro senken|-|-"),
        ("Zahnarzt am 2.1.", "Zahnarzt|2027-01-02|-"),
        ("Zahnarzt am 2. Januar um 9:15", "Zahnarzt|2027-01-02|09:15"),
        ("Zahnarzt 02.01.2027", "Zahnarzt|2027-01-02|-"),
        ("Zahnarzt Samstag, 2. Jan. 9 Uhr", "Zahnarzt|2027-01-02|09:00"),
        ("A 31.02.", "A 31.02.|-|-"),
        ("A am 2.1", "A|2027-01-02|-"),
        ("Kapitel 2.1. lesen", "Kapitel 2.1. lesen|-|-"),
        ("A 12 oder 13 Uhr", "A 12 oder 13 Uhr|-|-"),
        ("A 12:00 und 14:00", "A 12:00 und 14:00|-|-"),
        ("A von 10 bis 12 Uhr", "A von 10 bis 12 Uhr|-|-"),
        ("A 10-12 Uhr", "A 10-12 Uhr|-|-"),
        ("A um 10 oder 11", "A um 10 oder 11|-|-"),
        ("A Samstag oder Sonntag", "A Samstag oder Sonntag|-|-"),
        ("A bis 12 Uhr abholen", "A abholen|-|12:00"),
        ("A nach 12 Uhr", "A nach 12 Uhr|-|-"),
        ("A zehn nach drei", "A zehn nach drei|-|-"),
        ("A um zehn nach drei", "A|-|15:10"),
        ("A um fünf vor halb drei", "A|-|14:25"),
        ("A Dienstag", "A|2026-12-29|-"),
        ("A Dienstag um 9 Uhr", "A|2027-01-05|09:00"),
        ("A nächsten Dienstag", "A|2027-01-05|-"),
        ("A in 3 Tagen um 10 Uhr", "A|2027-01-01|10:00"),
        ("A übermorgen", "A|2026-12-31|-"),
        ("A in einer Woche", "A|2027-01-05|-"),
        ("Morgen, 12 Uhr, Wäsche", "Wäsche|2026-12-30|12:00"),
        ("A (12 Uhr)", "A|-|12:00"),
        ("Geschirrspüler 12:30:15", "Geschirrspüler 12:30:15|-|-"),
        ("Lauf 1:30 h", "Lauf 1:30 h|-|-"),
        ("um 12 Uhr", "|-|12:00"),
        ("24 Uhr", "24 Uhr|-|-"),
        ("2 Uhren reparieren", "2 Uhren reparieren|-|-"),
        ("So ein Mist", "So ein Mist|-|-"),
        ("Um drei Kinder kümmern", "Um drei Kinder kümmern|-|-"),
        ("Psalm 12:15", "Psalm 12:15|-|-"),
        ("Milch, Brot 12 Uhr, Eier", "Milch, Brot, Eier|-|12:00"),
        ("A 2 Uhr nachmittags", "A|-|14:00"),
        ("Am Nachmittag um 3 anrufen", "anrufen|-|15:00"),
        ("A 12:00.", "A|-|12:00"),
        ("A am Sa um 10 Uhr", "A|2027-01-02|10:00"),
        ("Bericht von heute auf morgen", "Bericht von heute auf morgen|-|-"),
        ("A 9 Uhr und 15 Uhr", "A 9 Uhr und 15 Uhr|-|-"),
        ("A in 30 min morgen", "A in 30 min|2026-12-30|-"),
        ("Wohnung 3.12. Rechnung", "Wohnung Rechnung|2027-12-03|-"),
        ("Ein Ei um eins", "Ein Ei|-|13:00"),
        ("Arzt: 12 Uhr", "Arzt|-|12:00"),
        ("Montag um 9 Zahnarzt", "Zahnarzt|2027-01-04|09:00"),
        ("12 Uhr Arzt", "Arzt|-|12:00"),
        ("Buch bis Seite 12 lesen", "Buch bis Seite 12 lesen|-|-"),
        ("A heute 12:00", "A|2026-12-29|12:00"),
    ]

    @Test func germanTimesAndDays() {
        for (text, expected) in Self.cases {
            let reading = TodoPhrases.read(text, from: day("2026-12-29")) { _ in Self.now }
            let found = [TodoPhrases.strip(text, reading.passages.map(\.range)), reading.day?.id ?? "-", reading.time?.title ?? "-"].joined(separator: "|")
            #expect(found == expected, "\(text)")
        }
    }

    /// Every step of typing is a text of its own. None may crash or take more than it marks.
    @Test func everyBeginningIsHarmless() {
        for (text, _) in Self.cases {
            for end in text.indices {
                let part = String(text[..<end]), length = (part as NSString).length
                let reading = TodoPhrases.read(part, from: day("2026-12-29")) { _ in Self.now }
                #expect(reading.passages.allSatisfy { $0.range.length > 0 && NSMaxRange($0.range) <= length }, "\(part)")
                #expect(reading.time == nil || reading.passages.contains { $0.field == .time }, "\(part)")
            }
        }
    }
}

@MainActor
struct TodoDraftTests {
    @MainActor private final class Clock { var now = moment("2026-12-29", "10:26") }
    private let clock = Clock()

    private func draft(_ text: String) -> TodoDraft {
        var draft = TodoDraft(day: CalendarDay(clock.now), today: CalendarDay(clock.now))
        draft.write(text, at: clock.now)
        return draft
    }

    private func marked(_ draft: TodoDraft) -> [String] { draft.passages.map { (draft.title as NSString).substring(with: $0) } }

    @Test func theDishwasher() async {
        let now = clock.now
        let todos = TodoStore(archive: TodoArchive.none, now: { now }), center = MemoryReminderCenter(), reminders = Reminders(center: center)
        let draft = draft("Geschirrspüler 12 uhr")
        #expect(marked(draft) == ["12 uhr"] && draft.time?.title == "12:00" && draft.day == todos.today)
        #expect(todos.save(draft) && todos.save(draft))
        let entries = todos.day(todos.today).open
        #expect(entries.map(\.title) == ["Geschirrspüler"] && entries.map(\.time) == [ClockTime(hour: 12, minute: 0)])
        reminders.update(todos)
        await reminders.settle()
        #expect(center.reminders.map(\.title) == ["Geschirrspüler"] && center.reminders.map(\.date) == [moment("2026-12-29", "12:00")])
    }

    /// Return right after the last key: saving reads the text itself.
    @Test func savingReadsTheLastText() {
        let now = clock.now
        let todos = TodoStore(archive: TodoArchive.none, now: { now })
        var draft = TodoDraft(day: todos.today)
        draft.title = "Morgen um 12 Uhr Wäsche aufhängen"
        #expect(todos.save(draft))
        let entry = todos.day(day("2026-12-30")).open.first
        #expect(entry?.title == "Wäsche aufhängen" && entry?.time?.title == "12:00")
    }

    @Test func aTimeAloneIsNoTodo() {
        let now = clock.now
        let todos = TodoStore(archive: TodoArchive.none, now: { now })
        #expect(todos.problem(draft("um 12 Uhr")) == .empty && !todos.save(draft("um 12 Uhr")))
    }

    @Test func correctionsInTheTextFollow() {
        var draft = draft("Geschirrspüler 12:00")
        draft.write("Geschirrspüler 12:30", at: clock.now)
        #expect(draft.time?.title == "12:30" && draft.trimmedTitle == "Geschirrspüler")
        draft.write("Geschirrspüler morgen", at: clock.now)
        #expect(draft.time == nil && draft.day == day("2026-12-30"))
        draft.write("Geschirrspüler", at: clock.now)
        #expect(draft.time == nil && draft.day == day("2026-12-29"))
    }

    @Test func aChoiceReplacesTheWords() {
        var draft = draft("Friseur morgen um 12 Uhr anrufen")
        draft.time = ClockTime(hour: 13, minute: 0)
        #expect(draft.title == "Friseur morgen anrufen" && draft.time?.title == "13:00" && draft.day == day("2026-12-30"))
        draft.write("Friseur morgen anrufen bitte", at: clock.now)
        #expect(draft.time?.title == "13:00" && draft.trimmedTitle == "Friseur anrufen bitte")
        // Each field for itself
        draft.day = day("2027-01-02")
        #expect(draft.title == "Friseur anrufen bitte" && draft.time?.title == "13:00")
        draft.time = nil
        #expect(draft.time == nil && draft.day == day("2027-01-02") && draft.title == "Friseur anrufen bitte")
    }

    @Test func aRemovedTimeStaysAway() {
        var draft = draft("Friseur 12:00 anrufen")
        draft.time = nil
        #expect(draft.title == "Friseur anrufen" && draft.time == nil)
        draft.write("Friseur anrufen 2", at: clock.now)
        #expect(draft.time == nil)
        // Written anew, it counts again.
        draft.write("Friseur anrufen um 14 Uhr", at: clock.now)
        #expect(draft.time?.title == "14:00")
    }

    @Test func relativeTimesAreFixedOnceWritten() {
        var draft = draft("Wäsche in 30 min")
        clock.now += 600
        draft.write("Wäsche aufhängen in 30 min", at: clock.now)
        #expect(draft.time?.title == "10:56" && draft.day == day("2026-12-29"))
        clock.now = moment("2026-12-29", "23:50")
        draft = self.draft("Wäsche in 30 min")
        #expect(draft.time?.title == "00:20" && draft.day == day("2026-12-30"))
        draft.time = ClockTime(hour: 0, minute: 30)
        #expect(draft.day == day("2026-12-30"), "The day was meant as well")
    }

    @Test func todayMovesOnAtMidnight() {
        var draft = draft("Wäsche")
        clock.now = moment("2026-12-30", "00:05")
        draft.write("Wäsche 12:00", at: clock.now)
        #expect(draft.day == day("2026-12-30"))
        var shown = TodoDraft(day: day("2027-01-05"), today: day("2026-12-29"))
        shown.write("Wäsche 12:00", at: clock.now)
        #expect(shown.day == day("2027-01-05"))
    }

    @Test func aPastTimeIsSettledWithoutTheWords() {
        let now = clock.now
        let todos = TodoStore(archive: TodoArchive.none, now: { now })
        var draft = draft("Geschirrspüler um 9 Uhr heute")
        #expect(todos.problem(draft) == .timeHasPassed && !todos.save(draft))
        draft.time = nil
        #expect(todos.save(draft))
        #expect(todos.day(todos.today).open.map(\.title) == ["Geschirrspüler"] && Reminder.all(in: todos).isEmpty)
    }

    @Test func storedNamesAreNeverRead() throws {
        let now = clock.now
        let old = Todo(id: UUID(), title: "Geschirrspüler 12:00", day: day("2026-12-29"), time: ClockTime(hour: 11, minute: 0), createdAt: now, changedAt: now)
        var draft = TodoDraft(old)
        draft.write("Geschirrspüler 12:00 an", at: now)
        #expect(draft.passages.isEmpty && draft.trimmedTitle == "Geschirrspüler 12:00 an" && draft.time?.title == "11:00")
    }
}

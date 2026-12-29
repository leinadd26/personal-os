import Foundation
import Testing
import UIKit
@testable import PersonalOS

private func day(_ id: String) -> CalendarDay { CalendarDay(id: id)! }

@MainActor private final class Clock {
    var now: Date
    init(_ id: String, _ time: String = "09:00") { now = day(id).date(at: ClockTime(id: time)!) }
    func set(_ id: String, _ time: String = "09:00") { now = day(id).date(at: ClockTime(id: time)!) }
}

struct RoutineScheduleTests {
    private func schedule(_ unit: RepeatRule.Unit, _ count: Int, _ basis: Routine.Basis, _ start: String) -> Routine.Schedule {
        Routine.Schedule(rule: RepeatRule(unit: unit, count: count), basis: basis, start: day(start))
    }

    @Test func theTowelEveryFourDays() {
        let done = day("2027-01-06")
        let fixed = schedule(.day, 4, .fixed, "2027-01-04")
        #expect(fixed.next(after: day("2027-01-04"), doneOn: done) == day("2027-01-08"))
        #expect(fixed.next(after: day("2027-01-08"), doneOn: day("2027-01-08")) == day("2027-01-12"))
        let moving = schedule(.day, 4, .completion, "2027-01-04")
        #expect(moving.next(after: day("2027-01-04"), doneOn: done) == day("2027-01-10"))
        #expect(moving.next(after: day("2027-01-10"), doneOn: day("2027-01-10")) == day("2027-01-14"))
    }

    @Test func saturdaysStaySaturdays() {
        let fixed = schedule(.week, 1, .fixed, "2027-01-02")
        #expect(fixed.next(after: day("2027-01-02"), doneOn: day("2027-01-05")) == day("2027-01-09"))
        #expect(fixed.next(after: day("2027-01-02"), doneOn: day("2027-01-09")) == day("2027-01-16"), "Done on a regular day, so the one after it")
        #expect(schedule(.week, 2, .fixed, "2027-01-02").next(after: day("2027-01-02"), doneOn: day("2027-01-10")) == day("2027-01-16"))
    }

    @Test func aShortMonthShortensOnlyItself() {
        let fixed = schedule(.month, 1, .fixed, "2027-01-31")
        let dates = fixed.dates(from: day("2027-01-31"), today: day("2027-01-01"), count: 5)
        #expect(dates.map(\.id) == ["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30", "2027-05-31"])
        let leap = schedule(.month, 1, .fixed, "2028-01-31")
        #expect(leap.regularDate(after: day("2028-01-31")) == day("2028-02-29"))
        #expect(schedule(.month, 12, .fixed, "2028-02-29").dates(from: day("2028-02-29"), today: day("2028-02-29"), count: 5).map(\.id)
            == ["2028-02-29", "2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"])
    }

    /// The clocks change on 28 March. Days are counted, not hours.
    @Test func changingClocksMoveNoDate() {
        #expect(schedule(.day, 1, .fixed, "2027-03-27").dates(from: day("2027-03-27"), today: day("2027-03-27"), count: 3).map(\.id) == ["2027-03-27", "2027-03-28", "2027-03-29"])
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let before = day("2027-03-27").date(at: ClockTime(hour: 9, minute: 0), in: berlin)
        let after = day("2027-03-28").date(at: ClockTime(hour: 9, minute: 0), in: berlin)
        #expect(after.timeIntervalSince(before) == 23 * 3600)
        #expect(ClockTime(day("2027-10-31").date(at: ClockTime(hour: 9, minute: 0), in: berlin), in: berlin).title == "09:00")
        let skipped = day("2027-03-28").date(at: ClockTime(hour: 2, minute: 30), in: berlin)
        #expect(CalendarDay(skipped, in: berlin) == day("2027-03-28"))
    }

    /// What the calendar shows is what ticking off leads to, for every rule.
    @Test func previewAndCalculationAgree() {
        for unit in RepeatRule.Unit.allCases {
            for count in [1, 2, 3, 7] {
                for basis in Routine.Basis.allCases {
                    let schedule = schedule(unit, count, basis, "2027-01-31")
                    let today = day("2027-02-03")
                    let list = schedule.dates(from: schedule.start, today: today, count: 6)
                    var due = schedule.start, walked = [due]
                    while walked.count < 6 {
                        due = schedule.next(after: due, doneOn: max(due, today))
                        walked.append(due)
                    }
                    #expect(list == walked, "\(unit) \(count) \(basis)")
                    for (from, to) in [(0, 5), (2, 4), (3, 3)] {
                        #expect(schedule.dates(from: schedule.start, today: today, in: list[from]...list[to]) == Array(list[from...to]), "\(unit) \(count) \(basis)")
                    }
                }
            }
        }
    }
}

@MainActor
struct TodoStoreTests {
    private let clock = Clock("2027-01-04")

    private func store(_ archive: TodoArchive = .none) -> TodoStore { TodoStore(archive: archive, now: { clock.now }) }

    private func add(_ title: String, _ id: String = "2027-01-04", _ time: String? = nil, to store: TodoStore) -> UUID {
        var draft = TodoDraft(day: day(id))
        draft.title = title
        draft.time = time.flatMap(ClockTime.init(id:))
        #expect(store.save(draft))
        return draft.id
    }

    @Test func savingTwiceMakesOne() {
        let todos = store()
        var draft = TodoDraft(day: todos.today)
        #expect(!todos.save(draft))
        draft.title = " \n "
        #expect(todos.problem(draft) == .empty && !todos.save(draft) && todos.book.todos.isEmpty)
        draft.title = "  Geschirrspüler ausräumen\n"
        #expect(todos.save(draft) && todos.save(draft))
        #expect(todos.book.todos.count == 1)
        #expect(todos.day(todos.today).open.map(\.title) == ["Geschirrspüler ausräumen"])
        #expect(Reminder.all(in: todos).isEmpty)
    }

    @Test func aPastTimeNeedsADecision() {
        let todos = store()
        var draft = TodoDraft(day: todos.today)
        draft.title = "Anrufen"
        draft.time = ClockTime(hour: 8, minute: 59)
        #expect(todos.problem(draft) == .timeHasPassed && !todos.save(draft))
        draft.time = nil
        #expect(todos.save(draft))
    }

    @Test func todayComesFirstByTimeThenWhatIsLeft() {
        let todos = store()
        _ = add("Ohne", to: todos)
        _ = add("Spät", "2027-01-04", "18:00", to: todos)
        _ = add("Früh", "2027-01-04", "10:00", to: todos)
        clock.set("2027-01-06")
        todos.refresh()
        _ = add("Neu", "2027-01-06", to: todos)
        let list = todos.day(todos.today)
        #expect(list.open.map(\.title) == ["Neu"] && list.overdue.count == 3 && list.openCount == 4)
        #expect(list.overdue.allSatisfy { $0.day == day("2027-01-04") })
        #expect(todos.day(day("2027-01-04")).open.map(\.title) == ["Früh", "Spät", "Ohne"], "The calendar keeps the original day")
        #expect(todos.day(day("2027-01-05")).isEmpty, "No daily copies")
    }

    @Test func aTickCanBeTakenBack() throws {
        let todos = store()
        _ = add("Müll", to: todos)
        let open = try #require(todos.day(todos.today).open.first)
        todos.setDone(open, true)
        todos.setDone(open, true)
        #expect(todos.day(todos.today).openCount == 0)
        todos.setDone(try #require(todos.day(todos.today).done.first), false)
        #expect(todos.day(todos.today).open.map(\.title) == ["Müll"])
    }

    @Test func removingCanBeUndone() {
        let todos = store()
        let id = add("Müll", to: todos)
        todos.remove(id)
        #expect(todos.day(todos.today).isEmpty && todos.lastRemoval?.id == id)
        todos.undoRemoval()
        #expect(todos.day(todos.today).open.count == 1 && todos.lastRemoval == nil)
    }

    private func towel(_ basis: Routine.Basis, in todos: TodoStore) -> UUID {
        todos.addRoutine("Handtuch wechseln")
        let id = todos.currentRoutine!.id
        todos.setRule(id, RepeatRule(unit: .day, count: 4))
        todos.setBasis(id, basis)
        return id
    }

    @Test(arguments: [(Routine.Basis.fixed, "2027-01-08", "2027-01-12"), (.completion, "2027-01-10", "2027-01-14")])
    func aRoutineDoneTwoDaysLate(basis: Routine.Basis, next: String, afterwards: String) throws {
        let todos = store()
        let id = towel(basis, in: todos)
        clock.set("2027-01-06")
        todos.refresh()
        let open = try #require(todos.day(todos.today).overdue.first)
        #expect(open.day == day("2027-01-04") && todos.day(todos.today).openCount == 1)
        todos.setDone(open, true)
        // A second tick on the same old line can't reach the next date.
        todos.setDone(open, true)
        let routine = try #require(todos.book.routines[id])
        #expect(todos.nextDates(routine).prefix(2).map(\.id) == [next, afterwards])
        #expect(todos.day(day(next)).open.count == 1)
        let later = try #require(todos.day(day(afterwards)).expected.first)
        #expect(!later.canToggle && later.state == (basis == .fixed ? .planned : .preliminary))
        // And back
        todos.setDone(try #require(todos.day(todos.today).done.first), false)
        #expect(todos.due(routine) == day("2027-01-04") && todos.day(todos.today).openCount == 1)
    }

    @Test func missedCyclesLeaveOneOpen() throws {
        let todos = store()
        let id = towel(.fixed, in: todos)
        clock.set("2027-01-15")
        todos.refresh()
        #expect(todos.day(todos.today).openCount == 1)
        todos.setDone(try #require(todos.day(todos.today).overdue.first), true)
        #expect(todos.due(todos.book.routines[id]!) == day("2027-01-16"))
        #expect(todos.day(todos.today).openCount == 0)
    }

    @Test func pausingHoldsEverythingAndKeepsTheHistory() throws {
        let todos = store()
        let id = towel(.fixed, in: todos)
        todos.setDone(try #require(todos.day(todos.today).open.first), true)
        todos.setPaused(id, true)
        clock.set("2027-01-19")
        todos.refresh()
        #expect(todos.day(todos.today).isEmpty && Reminder.all(in: todos).isEmpty)
        #expect(todos.day(day("2027-01-04")).done.count == 1)
        todos.setPaused(id, false)
        #expect(todos.due(todos.book.routines[id]!) == day("2027-01-20"), "Still every four days, without making up")
        #expect(todos.day(todos.today).openCount == 0)
        todos.setArchived(id, true)
        #expect(todos.routines().isEmpty && todos.routines(archived: true).count == 1 && todos.day(day("2027-01-04")).done.count == 1)
    }

    @Test func changingTheRuleKeepsTheOpenDate() throws {
        let todos = store()
        let id = towel(.fixed, in: todos)
        todos.setDone(try #require(todos.day(todos.today).open.first), true)
        #expect(todos.due(todos.book.routines[id]!) == day("2027-01-08"))
        todos.setRule(id, .weekly)
        #expect(todos.nextDates(todos.book.routines[id]!).map(\.id) == ["2027-01-08", "2027-01-15", "2027-01-22", "2027-01-29"])
        todos.setNextDate(id, day("2027-01-09"))
        #expect(todos.nextDates(todos.book.routines[id]!).first == day("2027-01-09"))
    }

    @Test func aRestartKeepsEverythingAndAccountsStayApart() {
        let folder = URL.temporaryDirectory.appending(path: "TodoTests-\(UUID().uuidString)")
        let archive = TodoArchive(folder: folder), mine = UUID(), other = UUID()
        var todos = store(archive)
        _ = add("Meins", to: todos)
        todos.use(account: mine)
        todos = store(archive)
        #expect(todos.day(todos.today).open.map(\.title) == ["Meins"])
        todos.use(account: other)
        #expect(todos.day(todos.today).isEmpty)
        _ = add("Anderes", to: todos)
        todos.use(account: mine)
        #expect(todos.day(todos.today).open.map(\.title) == ["Meins"])
    }

    @Test func everySymbolExists() {
        for symbol in RoutineSymbol.words.map(\.symbol) + [RoutineSymbol.fallback] {
            #expect(UIImage(systemName: symbol) != nil, "\(symbol)")
        }
        #expect(RoutineSymbol.name(for: "Handtuch waschen") == "shower" && RoutineSymbol.name(for: "Irgendwas") == "repeat")
    }

    // MARK: Reminders

    @Test func remindersFollowEveryChange() async throws {
        let todos = store(), center = MemoryReminderCenter(), reminders = Reminders(center: center)
        func settled() async -> [String] {
            reminders.update(todos)
            await reminders.settle()
            return center.reminders.map { "\($0.title) \(ClockTime($0.date).title)" }
        }
        let id = add("Wäsche", "2027-01-04", "15:30", to: todos)
        #expect(await settled() == ["Wäsche 15:30"])
        #expect(await settled() == ["Wäsche 15:30"] && center.addCount == 1, "Nothing is planned twice")
        var draft = TodoDraft(todos.book.todos[id]!)
        draft.time = ClockTime(hour: 16, minute: 0)
        #expect(todos.save(draft))
        #expect(await settled() == ["Wäsche 16:00"])
        // A restart finds them again.
        let restarted = Reminders(center: center)
        restarted.update(todos)
        await restarted.settle()
        #expect(center.addCount == 2)

        let open = try #require(todos.day(todos.today).open.first)
        todos.setDone(open, true)
        #expect(await settled().isEmpty)
        todos.setDone(try #require(todos.day(todos.today).done.first), false)
        #expect(await settled() == ["Wäsche 16:00"])
        todos.remove(id)
        #expect(await settled().isEmpty)
        todos.undoRemoval()
        #expect(await settled() == ["Wäsche 16:00"])

        // Shown once, then never again. It leaves with the to-do.
        clock.set("2027-01-04", "16:01")
        center.deliver(until: clock.now)
        #expect(await settled().isEmpty && center.shownIDs.count == 1)
        todos.setDone(try #require(todos.day(todos.today).open.first), true)
        #expect(await settled().isEmpty && center.shownIDs.isEmpty)
    }

    @Test func aRoutineRemindsOnlyOfTheOpenDate() throws {
        let todos = store()
        let id = towel(.completion, in: todos)
        #expect(Reminder.all(in: todos).isEmpty)
        todos.setTime(id, ClockTime(hour: 10, minute: 0))
        #expect(Reminder.all(in: todos).map { CalendarDay($0.date) } == [todos.today])
        todos.setDone(try #require(todos.day(todos.today).open.first), true)
        #expect(Reminder.all(in: todos).map { CalendarDay($0.date) } == [day("2027-01-08")])
        todos.setPaused(id, true)
        #expect(Reminder.all(in: todos).isEmpty)
    }

    @Test func aRefusalChangesNothingButTheHint() async {
        let center = MemoryReminderCenter(permission: .undecided, answer: .denied), reminders = Reminders(center: center)
        await reminders.checkPermission()
        #expect(reminders.permission == .undecided)
        await reminders.ask()
        #expect(reminders.permission == .denied)
    }

    // MARK: Quick entry and light

    @Test func askingAgainKeepsTheDraft() {
        let desk = TodoDesk()
        desk.capture(on: day("2027-01-04"))
        desk.draft?.title = "Halb geschr"
        let id = desk.draft?.id
        desk.capture(on: day("2027-01-05"))
        #expect(desk.draft?.id == id && desk.draft?.title == "Halb geschr" && desk.captureRequests == 2)
    }

    @Test func theLightNeverDisturbsABlock() {
        let desk = TodoDesk(), now = clock.now
        desk.glint(count: 2, isFocusing: true, isCovered: false, at: now)
        desk.uncover(count: 2, isFocusing: false, at: now)
        #expect(desk.glints == 0)
        desk.glint(count: 0, isFocusing: false, isCovered: false, at: now)
        #expect(desk.glints == 0)
        desk.glint(count: 2, isFocusing: false, isCovered: false, at: now)
        desk.glint(count: 3, isFocusing: false, isCovered: false, at: now.addingTimeInterval(2))
        #expect(desk.glints == 1, "Close events are one")
        desk.glint(count: 3, isFocusing: false, isCovered: true, at: now.addingTimeInterval(10))
        #expect(desk.glints == 1)
        desk.uncover(count: 3, isFocusing: false, at: now.addingTimeInterval(20))
        desk.uncover(count: 3, isFocusing: false, at: now.addingTimeInterval(40))
        #expect(desk.glints == 2)
    }
}

import Foundation
import Testing
@testable import PersonalOS

/// A clock the tests can turn.
@MainActor
private final class Clock {
    var now: Date

    init(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 10, _ minute: Int = 0) {
        now = Self.date(year, month, day, hour, minute)
    }

    func set(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) {
        now = Self.date(year, month, day, hour, minute)
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

private func day(_ id: String) -> CalendarDay { CalendarDay(id: id)! }

@MainActor
struct PlannerStorageTests {
    private let clock = Clock(2026, 12, 26)
    private let folder = URL.temporaryDirectory.appending(path: "PlannerTests-\(UUID().uuidString)")

    private func makePlanner() -> PlannerStore {
        PlannerStore(archive: PlanArchive(folder: folder), now: { clock.now })
    }

    private var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @Test func lookingAtDaysCreatesNoDraft() {
        let planner = makePlanner()
        _ = planner.store(for: planner.today)
        planner.go(to: .tomorrow)
        _ = planner.store(for: planner.tomorrow)
        planner.open(day("2027-02-03"))
        _ = planner.store(for: day("2027-02-03"))
        #expect(planner.entries.isEmpty)
        #expect(files.isEmpty)
    }

    @Test func aRestartBringsEverythingBack() throws {
        let first = makePlanner()
        let today = first.store(for: first.today)
        today.append(.sport)
        let anchor = try #require(today.plan.items.first?.anchor)
        today.setSymbol("house", for: anchor.id)
        today.rename(anchor, to: "Aufstehen")
        let tomorrow = first.store(for: first.tomorrow)
        tomorrow.append(.productive)
        tomorrow.toggleMode()
        first.go(to: .calendar)

        let second = makePlanner()
        #expect(second.destination == .today)
        #expect(second.page == .day(day("2026-12-26")))
        #expect(second.store(for: second.today).plan == today.plan)
        #expect(second.store(for: second.today).isPlanning)
        #expect(second.store(for: second.today).plan.items.first?.anchor?.symbol == "house")
        #expect(second.store(for: second.today).plan.items.first?.anchor?.name == "Aufstehen")
        #expect(second.store(for: second.tomorrow).plan == tomorrow.plan)
        #expect(second.store(for: second.tomorrow).mode == .overview)
        #expect(files == ["2026-12-26.json", "2026-12-27.json"])
    }

    @Test func daysStaySeparate() {
        let planner = makePlanner()
        planner.store(for: planner.today).append(.sport)
        let tomorrow = planner.store(for: planner.tomorrow)
        #expect(tomorrow.plan.isUntouched)
        tomorrow.append(.productive)
        tomorrow.append(.productive)
        #expect(planner.store(for: planner.today).plan.items.count == 4)
        #expect(planner.entries[planner.tomorrow]?.plan.items.count == 5)
    }

    @Test func undoingTheOnlyChangeRemovesTheDraft() throws {
        let planner = makePlanner()
        let store = planner.store(for: planner.today)
        store.append(.sport)
        #expect(planner.entries.count == 1)
        store.remove(try #require(store.plan.items.last?.id))
        #expect(planner.entries.isEmpty)
        #expect(files.isEmpty)
        store.undoRemoval()
        #expect(planner.entries.count == 1)
    }

    @Test func aDamagedFileIsPutAsideAndCostsNothingElse() throws {
        let first = makePlanner()
        first.store(for: first.today).append(.sport)
        try Data("kaputt".utf8).write(to: folder.appending(path: "2026-12-27.json"))
        let second = makePlanner()
        #expect(second.entries.count == 1)
        #expect(files.contains("2026-12-27.json.damaged"))
    }

    @Test func aFailedSaveIsReportedAndRepeated() throws {
        // A file where the folder should be makes writing impossible.
        try Data().write(to: folder)
        let planner = makePlanner()
        planner.store(for: planner.today).append(.sport)
        #expect(planner.unsavedDays == [planner.today])
        try FileManager.default.removeItem(at: folder)
        planner.retrySaving()
        #expect(planner.unsavedDays.isEmpty)
        #expect(makePlanner().entries.count == 1)
    }
}

@MainActor
struct PlannerDateTests {
    private let clock = Clock(2026, 12, 31, 23, 50)

    private func makePlanner() -> PlannerStore {
        PlannerStore(now: { clock.now })
    }

    @Test func atMidnightTodayMovesOnToThePlannedDay() {
        let planner = makePlanner()
        planner.store(for: planner.today).append(.sport)
        let tomorrow = planner.store(for: planner.tomorrow)
        tomorrow.append(.productive)
        tomorrow.toggleMode()
        planner.go(to: .today)

        clock.set(2027, 1, 1)
        planner.refreshToday()
        #expect(planner.today == day("2027-01-01"))
        #expect(planner.page == .day(day("2027-01-01")))
        #expect(planner.destination == .today)
        #expect(planner.month == CalendarMonth(year: 2027, month: 1))
        let store = planner.store(for: planner.today)
        #expect(store.mode == .overview)
        #expect(store.plan.items.count == 4)
        #expect(planner.store(for: planner.tomorrow).plan.isUntouched)
    }

    @Test func whoeverEditsTomorrowStaysOnThatDate() {
        let planner = makePlanner()
        planner.go(to: .tomorrow)
        let store = planner.store(for: planner.tomorrow)
        store.append(.sport)
        clock.set(2027, 1, 1)
        planner.refreshToday()
        #expect(planner.page == .day(day("2027-01-01")))
        #expect(planner.destination == .today)
        #expect(planner.store(for: planner.today) === store)
        #expect(store.isPlanning)
    }

    @Test func aDateChosenInTheCalendarStays() {
        let planner = makePlanner()
        planner.go(to: .calendar)
        planner.open(day("2026-12-31"))
        clock.set(2027, 1, 1)
        planner.refreshToday()
        #expect(planner.page == .day(day("2026-12-31")))
        #expect(planner.destination == .calendar)
        #expect(planner.store(for: day("2026-12-31")).isReadOnly)
    }

    @Test func returningAfterDaysShowsTheCurrentDay() {
        let planner = makePlanner()
        planner.go(to: .tomorrow)
        clock.set(2027, 1, 4, 8)
        planner.refreshToday()
        #expect(planner.page == .day(day("2027-01-04")))
    }

    @Test func aNameTypedOverMidnightStaysWithItsDay() throws {
        let planner = makePlanner()
        let old = planner.store(for: planner.today)
        old.startRenaming(try #require(old.plan.items.last?.anchor))
        old.typeName("Silvester")
        clock.set(2027, 1, 1)
        planner.refreshToday()
        #expect(old.renaming == nil)
        #expect(planner.entries[day("2026-12-31")]?.plan.items.last?.anchor?.name == "Silvester")
        #expect(planner.entries[day("2027-01-01")] == nil)
    }

    @Test func nothingChangesAPastDay() throws {
        let planner = makePlanner()
        let old = planner.store(for: planner.today)
        old.append(.sport)
        old.append(.productive)
        old.remove(try #require(old.plan.items.last?.id))
        let before = old.plan
        clock.set(2027, 1, 1)
        planner.refreshToday()

        old.undoRemoval()
        old.apply(SampleCatalog.templates[0])
        old.toggleMode()
        old.append(.sport)
        old.setSymbol("house", for: before.items[0].id)
        #expect(old.plan == before)
        #expect(planner.entries[day("2026-12-31")] == DayEntry(status: .draft, plan: before))
        // Nothing is carried over either.
        #expect(planner.store(for: planner.today).plan.isUntouched)
    }

    @Test func leavingADayEndsItsUndo() throws {
        let planner = makePlanner()
        let store = planner.store(for: planner.today)
        store.remove(store.plan.items[0].id)
        planner.go(to: .tomorrow)
        #expect(store.lastRemoval == nil)
    }

    @Test func theCalendarRemembersMonthAndSelection() {
        let planner = makePlanner()
        planner.go(to: .calendar)
        #expect(planner.month == CalendarMonth(year: 2026, month: 12))
        planner.showMonth(planner.month.adding(months: 2))
        planner.open(day("2027-02-14"))
        planner.go(to: .calendar)
        #expect(planner.month == CalendarMonth(year: 2027, month: 2))
        #expect(planner.selectedDay == day("2027-02-14"))
        // Choosing the calendar once more leads back to the present.
        planner.go(to: .calendar)
        #expect(planner.month == CalendarMonth(year: 2026, month: 12))
    }

    @Test func futureDaysCanBeFinishedAndReopened() {
        let planner = makePlanner()
        let store = planner.store(for: day("2027-03-01"))
        store.toggleMode()
        #expect(planner.entries[day("2027-03-01")]?.status == .planned)
        store.toggleMode()
        store.append(.sport)
        #expect(planner.entries[day("2027-03-01")]?.status == .draft)
    }

    @Test func midnightIsNear() {
        #expect(makePlanner().timeUntilMidnight == 600)
    }
}

struct CalendarDayTests {
    @Test func monthsAndYearsRollOver() {
        #expect(day("2026-12-31").adding(days: 1) == day("2027-01-01"))
        #expect(day("2027-01-01").adding(days: -1) == day("2026-12-31"))
        #expect(day("2028-02-28").adding(days: 1) == day("2028-02-29"))
        // Daylight saving time begins and ends on these days.
        #expect(day("2026-03-28").adding(days: 2) == day("2026-03-30"))
        #expect(day("2026-10-24").adding(days: 2) == day("2026-10-26"))
        #expect(CalendarMonth(year: 2026, month: 12).adding(months: 1) == CalendarMonth(year: 2027, month: 1))
        #expect(CalendarMonth(year: 2027, month: 1).adding(months: -1) == CalendarMonth(year: 2026, month: 12))
        #expect(CalendarMonth(year: 2027, month: 1).adding(months: -13) == CalendarMonth(year: 2025, month: 12))
    }

    @Test func impossibleDaysAreRejected() {
        #expect(CalendarDay(id: "2026-02-30") == nil)
        #expect(CalendarDay(id: "heute") == nil)
    }

    @Test func theLocalTimeZoneDecides() throws {
        let moment = Date(timeIntervalSince1970: 1_798_759_800) // 2026-12-31 23:30 GMT
        #expect(CalendarDay(moment, in: .gmt) == day("2026-12-31"))
        #expect(CalendarDay(moment, in: try #require(TimeZone(identifier: "Europe/Berlin"))) == day("2027-01-01"))
    }

    @Test func weeksStartOnMonday() {
        let december = CalendarMonth(year: 2026, month: 12)
        #expect(december.days.count == 31)
        #expect(december.weeks.count == 5)
        #expect(december.weeks[0][0] == nil)
        #expect(december.weeks[0][1] == day("2026-12-01"))
        #expect(CalendarMonth(year: 2027, month: 2).weeks.count == 4)
        #expect(CalendarMonth(year: 2027, month: 5).weeks.count == 6)
        #expect(december.weeks.allSatisfy { $0.count == 7 })
    }

    @Test func titlesAreGerman() {
        #expect(day("2026-12-26").title == "Samstag, 26. Dezember")
        #expect(day("2026-12-26").fullTitle == "Samstag, 26. Dezember 2026")
        #expect(CalendarMonth(year: 2027, month: 1).title == "Januar 2027")
    }
}

struct DaySummaryTests {
    private func summary(_ blocks: [(BlockKind, Activity?, Int)]) -> DaySummary {
        let items = blocks.flatMap { kind, activity, count in
            (0..<count).map { _ in PlanItem.block(ActivityBlock(kind: kind, activity: activity)) }
        }
        return DaySummary(DayPlan(items: Anchor.newDayDefaults().map(PlanItem.anchor) + items))
    }

    private let work = SampleCatalog.productiveActivities
    private let sport = SampleCatalog.sportActivities

    @Test func anEmptyDayHasNothingToCount() {
        #expect(summary([]).blockCount == 0)
        #expect(summary([]).top(3).isEmpty)
    }

    @Test func repeatedActivitiesAreGroupedAndCounted() {
        let day = summary([(.productive, work[0], 1), (.sport, sport[0], 1), (.productive, work[0], 1)])
        #expect(day.blockCount == 3)
        #expect(day.top(3).map(\.count) == [2, 1])
        #expect(day.remaining(besides: day.top(3)) == 0)
    }

    @Test func aLateSportBlockIsStillShown() {
        let day = summary([(.productive, work[0], 3), (.productive, work[1], 2), (.productive, work[2], 2), (.sport, sport[1], 1)])
        #expect(day.blockCount == 8)
        #expect(day.top(3).map(\.name) == ["Programmieren", "Lernen", "Schwimmen"])
        #expect(day.remaining(besides: day.top(3)) == 2)
        #expect(day.top(2).map(\.name) == ["Programmieren", "Schwimmen"])
        #expect(day.top(1).map(\.name) == ["Programmieren"])
    }

    @Test func unnamedBlocksShowTheirKind() {
        let day = summary([(.productive, nil, 7), (.sport, nil, 4), (.productive, work[3], 1)])
        #expect(day.blockCount == 12)
        #expect(day.top(3).map(\.name) == ["Produktiv", "Sport", "Haushalt"])
    }

    @Test func aFullDayCountsEveryBlock() {
        let day = summary([
            (.productive, work[0], 7), (.productive, work[1], 5), (.productive, work[2], 4),
            (.productive, work[3], 2), (.sport, sport[2], 1), (.sport, sport[0], 1),
        ])
        #expect(day.blockCount == 20)
        #expect(day.top(3).map(\.count) == [7, 5, 1])
        #expect(day.remaining(besides: day.top(3)) == 7)
    }

    @Test func equalCountsKeepTheOrderOfTheDay() {
        let day = summary([(.productive, work[2], 1), (.productive, work[0], 1), (.productive, work[1], 1)])
        #expect(day.top(3).map(\.name) == ["Lesen", "Programmieren", "Lernen"])
    }
}

@MainActor
struct TemplateTests {
    private let template = SampleCatalog.templates[0]

    /// The content without the identities.
    private func content(_ items: [PlanItem]) -> [String] {
        items.map { item in
            switch item {
            case .anchor(let a): "\(a.name) \(a.symbol)"
            case .block(let b): "\(b.kind) \(b.activity?.id ?? "-") \(b.workspace?.id ?? "-") \(b.durationMinutes ?? 0) \(b.pauseAfterMinutes)"
            }
        }
    }

    @Test func applyingCopiesEverythingWithNewIdentities() {
        let store = DayStore()
        store.apply(template)
        #expect(content(store.plan.items) == content(template.items))
        #expect(Set(store.plan.items.map(\.id)).isDisjoint(with: template.items.map(\.id)))
        #expect(store.plan.day == CalendarDay(.now))
    }

    @Test func changingTheDayLeavesTemplateAndOtherDaysAlone() throws {
        let planner = PlannerStore()
        let today = planner.store(for: planner.today), tomorrow = planner.store(for: planner.tomorrow)
        today.apply(template)
        tomorrow.apply(template)
        let original = content(SampleCatalog.templates[0].items), untouched = tomorrow.plan
        let anchor = try #require(today.plan.items.first?.anchor)
        let blocks = today.plan.items.compactMap(\.block)
        today.setSymbol("flag", for: anchor.id)
        #expect(today.plan.items.first?.anchor?.symbol == "flag")
        #expect(today.plan.items.first?.anchor?.name == anchor.name)
        #expect(today.plan.items.compactMap(\.block) == blocks)
        #expect(content(SampleCatalog.templates[0].items) == original)
        #expect(tomorrow.plan == untouched)
    }

    @Test func onlyAnUntouchedDayIsReplacedWithoutAsking() throws {
        #expect(DayPlan.newDay().isUntouched)
        let anchor = try #require(DayStore().plan.items.first?.anchor)
        #expect(anchor.symbol == "cup.and.saucer")

        let withSymbol = DayStore()
        withSymbol.setSymbol("sun.max", for: withSymbol.plan.items[0].id)
        #expect(!withSymbol.plan.isUntouched)

        let withName = DayStore()
        withName.rename(try #require(withName.plan.items[0].anchor), to: "Kaffee")
        #expect(!withName.plan.isUntouched)

        let withBlock = DayStore()
        withBlock.append(.sport)
        #expect(!withBlock.plan.isUntouched)

        let fewer = DayStore()
        fewer.remove(fewer.plan.items[0].id)
        #expect(!fewer.plan.isUntouched)
    }

    @Test func aFinishedDayIsNotReplaced() {
        let store = DayStore(plan: .sample(), mode: .overview)
        let before = store.plan
        store.apply(template)
        #expect(store.plan == before)
    }

    @Test func templatesOnlyUseOfferedSymbols() {
        let offered = Set(Anchor.symbols.map(\.id))
        let used = SampleCatalog.templates.flatMap(\.items).compactMap(\.anchor?.symbol) + Anchor.newDayDefaults().map(\.symbol)
        #expect(offered.count == 6)
        #expect(offered.isSuperset(of: used))
    }
}

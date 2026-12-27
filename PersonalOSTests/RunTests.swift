import Foundation
import Testing
@testable import PersonalOS

private func block(_ kind: BlockKind = .productive, _ minutes: Int? = nil, pause: Int = 15) -> ActivityBlock {
    ActivityBlock(kind: kind, durationMinutes: minutes, pauseAfterMinutes: pause)
}

private func plan(_ items: [Any]) -> DayPlan { plan(CalendarDay(id: "2026-12-26")!, items) }

private func plan(_ day: CalendarDay, _ items: [Any]) -> DayPlan {
    DayPlan(day: day, items: items.map { item in
        if let block = item as? ActivityBlock { return .block(block) }
        return .anchor(Anchor(name: item as! String))
    })
}

private let start = Date(timeIntervalSince1970: 1_798_300_000)
private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

struct DayRunTests {
    @Test func aDayWithoutBlocksCannotBeCarriedOut() {
        #expect(DayRun(plan: plan([]), at: start) == nil)
        #expect(DayRun(plan: plan(["Frühstück", "Mittagessen"]), at: start) == nil)
    }

    @Test func nothingStartsByItself() throws {
        let first = block(.productive, 25)
        var run = try #require(DayRun(plan: plan(["Frühstück", first]), at: start))
        #expect(run.phase == .ready(first.id))
        #expect(!run.hasBegun && !run.isMeasuring)
        #expect(run.nextStep == .start)
        #expect(run.anchorBeforeBlock?.name == "Frühstück")
        for step in [DayRun.Step.stop, .resume, .finish, .endPause] {
            let refused1 = !run.perform(step, at: start)
            #expect(refused1)
        }
        #expect(run.phase == .ready(first.id))
    }

    @Test func aBlockIsFollowedByItsPauseAndThenWaits() throws {
        let first = block(.productive, 25, pause: 10), second = block(.productive, 45)
        var run = try #require(DayRun(plan: plan([first, second]), at: start))
        run.perform(.start, at: start)
        // The planned time ends nothing.
        #expect(run.isActive)
        let refused2 = !run.perform(.stop, at: after(60))
        #expect(refused2, "Productive blocks cannot be interrupted")
        run.perform(.finish, at: after(1800))
        #expect(run.phase == .pause(after: first.id, since: after(1800)))
        #expect(run.pauseMinutes == 10)
        #expect(run.blockAfterPause == second && run.blockBeforePause == first)
        #expect(run.seconds(of: first.id) == 1800)

        run.perform(.endPause, at: after(4000))
        #expect(run.phase == .ready(second.id))
        #expect(!run.isMeasuring)
        run.perform(.start, at: after(9000))
        run.perform(.finish, at: after(9060))
        #expect(run.phase == .finished)
        #expect(run.nextStep == nil)
        let refused3 = !run.perform(.start, at: after(9100))
        #expect(refused3)
        #expect(run.completions.map(\.blockID) == [first.id, second.id])
    }

    @Test func noPauseAcrossAnAnchor() throws {
        let first = block(.productive, 25), second = block(.sport)
        var run = try #require(DayRun(plan: plan([first, "Mittagessen", second, "Abendessen"]), at: start))
        run.perform(.start, at: start)
        run.perform(.finish, at: after(60))
        #expect(run.phase == .ready(second.id))
        #expect(run.anchorBeforeBlock?.name == "Mittagessen")
        run.perform(.start, at: after(100_000))
        run.perform(.stop, at: after(100_010))
        run.perform(.finish, at: after(100_020))
        #expect(run.phase == .finished)
    }

    @Test func sportCanBeInterruptedAsOftenAsNeeded() throws {
        let sport = block(.sport), next = block()
        var run = try #require(DayRun(plan: plan([sport, next]), at: start))
        run.perform(.start, at: start)
        #expect(run.nextStep == .stop)
        let refused4 = !run.perform(.finish, at: after(10))
        #expect(refused4, "It has to be stopped first")
        run.perform(.stop, at: after(100))
        #expect(run.nextStep == .finish && !run.isMeasuring && run.isActive)
        #expect(RunReading(run, at: after(99_999)).value == "01:40")
        run.perform(.resume, at: after(500))
        let refused5 = !run.perform(.resume, at: after(505))
        #expect(refused5)
        #expect(RunReading(run, at: after(520)).value == "02:00")
        run.perform(.stop, at: after(530))
        // The pause starts with the confirmation, not when the time stops.
        run.perform(.finish, at: after(700))
        #expect(run.phase == .pause(after: sport.id, since: after(700)))
        #expect(run.seconds(of: sport.id) == 130)
        #expect(run.completions.first?.startedAt == start)
        #expect(run.completions.first?.endedAt == after(700))
    }

    @Test func aClockSetBackTakesNothingAway() {
        var watch = Stopwatch(startedAt: start)
        watch.stop(at: after(50))
        watch.resume(at: after(60))
        #expect(watch.elapsed(at: after(-1000)) == 50)
    }

    @Test func theTimelineLeavesOutTheCurrentEntry() throws {
        let a = block(), b = block(), c = block()
        var run = try #require(DayRun(plan: plan(["Früh", a, b, "Mittag", c, "Abend"]), at: start))
        func kinds(_ rows: [TimelineRow]) -> String {
            rows.map {
                switch $0 {
                case .anchor: "A"
                case .block: "B"
                case .pause: "p"
                case .slot: "?"
                }
            }.joined()
        }
        func check(_ past: String, _ upcoming: String) {
            #expect(kinds(run.timeline.past) == past)
            #expect(kinds(run.timeline.upcoming) == upcoming)
        }
        // The anchor before a waiting block is shown with the block, not a second time above it.
        check("", "pBABA")
        #expect(run.anchorBeforeBlock?.name == "Früh")
        run.perform(.start, at: start)
        check("A", "pBABA")
        run.perform(.finish, at: start)
        check("AB", "BABA")
        run.perform(.endPause, at: start)
        check("AB", "ABA")
        run.perform(.start, at: start)
        run.perform(.finish, at: start)
        check("ABB", "A")
        #expect(run.anchorBeforeBlock?.name == "Mittag")
        run.perform(.start, at: start)
        check("ABBA", "A")
        run.perform(.finish, at: start)
        check("ABBABA", "")
    }

    /// A viewport of 600 and a card of 200 points.
    @Test func theWayBackAppearsOnlyWhenNeeded() {
        func isAway(_ offset: CGFloat, past: CGFloat, content: CGFloat, was: Bool = false) -> Bool {
            EntryPosition(top: past, height: 200).isAway(offset: offset, viewport: 600, content: content, wasAway: was)
        }
        // A short day cannot be scrolled, only pulled.
        #expect(!isAway(-300, past: 0, content: 600))
        #expect(!isAway(300, past: 0, content: 600))
        // A little back into the past, and with the card still in sight
        #expect(!isAway(210, past: 300, content: 900))
        #expect(!isAway(-150, past: 300, content: 900))
        // Down to the later blocks
        #expect(!isAway(90, past: 0, content: 1500))
        #expect(isAway(110, past: 0, content: 1500))
        // At the limit it stays as it is.
        #expect(isAway(90, past: 0, content: 1500, was: true))
        #expect(!isAway(40, past: 0, content: 1500, was: true))
        // Far up in a long past
        #expect(isAway(0, past: 900, content: 1500))
        #expect(!isAway(900, past: 900, content: 1500, was: true))
        // Before anything has been measured
        #expect(!EntryPosition(top: 0, height: 0).isAway(offset: 0, viewport: 600, content: 600, wasAway: false))
    }

    @Test func storedRunsKeepEveryMoment() throws {
        var run = try #require(DayRun(plan: plan([block(.sport), block()]), at: start))
        let moment = after(0.123456)
        run.perform(.start, at: moment)
        run.perform(.stop, at: after(77.7))
        let copy = try JSONDecoder().decode(DayRun.self, from: JSONEncoder().encode(run))
        #expect(copy == run)
    }
}

struct RunReadingTests {
    private func read(_ kind: BlockKind, _ minutes: Int? = nil, after seconds: TimeInterval) throws -> RunReading {
        var run = try #require(DayRun(plan: plan([block(kind, minutes)]), at: start))
        run.perform(.start, at: start)
        return RunReading(run, at: after(seconds))
    }

    @Test(arguments: [
        (0.0, "25 min", "Verbleibend"), (1, "25 min", "Verbleibend"), (59, "25 min", "Verbleibend"), (60, "24 min", "Verbleibend"),
        (1500 - 360, "6 min", "Verbleibend"), (1500 - 359.5, "6 min", "Verbleibend"), (1500 - 359, "5:59", "Verbleibend"),
        (1500 - 320, "5:20", "Verbleibend"), (1500 - 61, "1:01", "Verbleibend"), (1500 - 60, "1:00", "Verbleibend"),
        (1500 - 59, "59 s", "Verbleibend"), (1500 - 9, "9 s", "Verbleibend"), (1500 - 0.4, "1 s", "Verbleibend"),
        (1500, "0 s", "Geplante Zeit erreicht"), (1500.9, "0 s", "Geplante Zeit erreicht"), (1501, "+1 s", "Zusätzlich"),
        (1560, "+1:00", "Zusätzlich"), (1859, "+5:59", "Zusätzlich"), (1860, "+6 min", "Zusätzlich"), (100 * 60, "+75 min", "Zusätzlich"),
    ] as [(TimeInterval, String, String)])
    func plannedTimeCountsDownAndThenUp(seconds: TimeInterval, text: String, caption: String) throws {
        let reading = try read(.productive, 25, after: seconds)
        #expect([reading.value, reading.unit].compactMap(\.self).joined(separator: " ") == text && reading.caption == caption)
        #expect(reading.end == after(25 * 60))
        #expect(abs(try #require(reading.progress) - min(1, seconds / 1500)) < 0.0001)
    }

    @Test(arguments: [(0.0, "00:00"), (59.9, "00:59"), (3599, "59:59"), (3600, "1:00:00"), (3661, "1:01:01"), (36_000, "10:00:00")] as [(TimeInterval, String)])
    func theStopwatchChangesToHours(seconds: TimeInterval, value: String) throws {
        let reading = try read(.sport, after: seconds)
        #expect(reading.value == value)
        #expect(reading.progress == nil && reading.unit == nil && reading.end == nil)
    }

    @Test func aRoundedDateDoesNotHoldBackASecond() {
        #expect(RunReading.stopwatch(59.9999999) == "01:00")
    }

    @Test func pausesCountOnAfterTheirEnd() throws {
        var run = try #require(DayRun(plan: plan([block(pause: 5), block()]), at: start))
        run.perform(.start, at: start)
        run.perform(.finish, at: start)
        #expect(RunReading(run, at: after(0)).value == "5:00")
        #expect(RunReading(run, at: after(8 * 60)).value == "+3:00")
    }
}

/// Another place to keep runs, as a later synchronisation would be.
private final class MemoryStorage: RunStorage, @unchecked Sendable {
    struct Full: Error {}
    var runs: [CalendarDay: DayRun] = [:]
    var example: DayRun?
    var isFull = false

    func load(_ day: CalendarDay) -> DayRun? { runs[day] }
    func loadAll() -> [DayRun] { Array(runs.values) }
    func save(_ run: DayRun) throws {
        if isFull { throw Full() }
        if run.isExample { example = run } else { runs[run.day] = run }
    }
    func loadExample() -> DayRun? { example }
    func removeExample() { example = nil }
}

@MainActor
struct RunStoreTests {
    private final class World {
        var now: Date
        var entries: [CalendarDay: DayEntry] = [:]
        init(_ now: Date) { self.now = now }
        func add(_ plan: DayPlan, _ status: PlanStatus = .planned) { entries[plan.day] = DayEntry(status: status, plan: plan) }
    }

    private let world: World
    private let folder = URL.temporaryDirectory.appending(path: "RunTests-\(UUID().uuidString)")
    private let today = CalendarDay(id: "2026-12-26")!

    init() {
        world = World(Self.date(26, 10))
    }

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func makeStore() -> RunStore {
        RunStore(archive: RunArchive(folder: folder), now: { [world] in world.now }) { [world] in world.entries[$0] }
    }

    private func wait(_ seconds: TimeInterval) { world.now += seconds }

    private var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @Test func onlyFinishedPlansWithBlocksAreCarriedOut() {
        #expect(makeStore().run == nil)
        world.add(plan(today, [block()]), .draft)
        #expect(makeStore().run == nil)
        world.add(plan(today, ["Frühstück"]))
        #expect(makeStore().run == nil)
        world.add(plan(today, [block()]))
        let store = makeStore()
        #expect(store.run?.day == today)
        // Looking at it stores nothing, and a changed plan is taken over until the first start.
        #expect(files.isEmpty)
        world.add(plan(today, [block(), block()]))
        store.refresh()
        #expect(store.run?.blocks.count == 2)
    }

    @Test func aRestartContinuesWithoutLosingOrDoublingTime() throws {
        world.add(plan(today, [block(.sport), block()]))
        makeStore().perform(.start)
        wait(3599)
        var store = makeStore()
        #expect(RunReading(try #require(store.run), at: world.now).value == "59:59")
        wait(1)
        #expect(RunReading(try #require(store.run), at: world.now).value == "1:00:00")
        store.perform(.stop)
        wait(5000)
        store = makeStore()
        #expect(RunReading(try #require(store.run), at: world.now).value == "1:00:00")
        store.perform(.finish)
        wait(120)
        store = makeStore()
        #expect(RunReading(try #require(store.run), at: world.now).value == "13")
        // The plan may change afterwards; what was begun stays.
        world.entries = [:]
        #expect(makeStore().run?.blocks.count == 2)
        #expect(files == ["2026-12-26.json"])
    }

    @Test func aSeriesOfTapsIsOneStep() {
        world.add(plan(today, [block(), block()]))
        let store = makeStore()
        store.perform(.start)
        wait(5)
        // Every tap hits whatever the button means by then.
        for _ in 1...12 {
            if let step = store.run?.nextStep { store.perform(step) }
            wait(0.15)
        }
        guard case .pause = store.run?.phase else { Issue.record("Skipped a step"); return }
        wait(0.5)
        #expect(store.perform(.endPause))
        #expect(!store.perform(.start))
    }

    @Test func aBlockRunsPastMidnightAndStaysWithItsDay() throws {
        world.now = Self.date(26, 23, 50)
        world.add(plan(today, [block(.productive, 25), "Nacht", block()]))
        let tomorrow = plan(today.adding(days: 1), [block(.sport)])
        world.add(tomorrow)
        let store = makeStore()
        store.perform(.start)
        world.now = Self.date(27, 0, 30)
        store.refresh()
        #expect(store.run?.day == today)
        #expect(!store.canMoveToToday)
        #expect(makeStore().run?.day == today)
        #expect(RunReading(try #require(store.run), at: world.now).value == "+15")

        // Still being worked on tonight, so the next block waits. Moving on is up to the user.
        store.perform(.finish)
        store.refresh()
        #expect(store.run?.day == today && store.run?.position == 2)
        #expect(store.canMoveToToday)
        wait(60)
        store.moveToToday()
        #expect(store.run?.plan == tomorrow)
        #expect(store.run?.hasBegun == false)
        #expect(makeStore().run?.day == tomorrow.day)
    }

    @Test func unfinishedBlocksDoNotMoveToTheNextDay() {
        world.add(plan(today, [block(), "Mittag", block()]))
        let store = makeStore()
        store.perform(.start)
        wait(60)
        store.perform(.finish)
        world.now = Self.date(27, 8)
        store.refresh()
        #expect(store.run == nil)
        #expect(makeStore().run == nil)
        // The day itself is kept.
        #expect(files == ["2026-12-26.json"])
    }

    @Test func aForgottenPauseCanBeLeft() {
        world.add(plan(today, [block(), block()]))
        let store = makeStore()
        store.perform(.start)
        wait(60)
        store.perform(.finish)
        world.now = Self.date(27, 8)
        store.refresh()
        #expect(store.run?.day == today && store.canMoveToToday)
        store.moveToToday()
        #expect(store.run == nil)
    }

    @Test func theExampleIsRepeatableAndTouchesNoRealDay() {
        let store = makeStore()
        store.startExample()
        #expect(store.run?.isExample == true)
        #expect(files == ["example.json"])
        wait(1)
        store.perform(.start)
        wait(60)
        #expect(makeStore().run?.isActive == true)
        store.startExample()
        #expect(store.run?.hasBegun == false)
        wait(1)
        store.closeExample()
        #expect(store.run == nil && files.isEmpty)

    }

    @Test func theExampleLeavesARealDayAlone() throws {
        world.add(plan(today, [block(pause: 10), block()]))
        var store = makeStore()
        #expect(store.run?.isExample == false && store.canStartExample)
        store.perform(.start)
        wait(60)
        #expect(!store.canStartExample, "Not beside a running block")
        store.startExample()
        #expect(store.run?.isExample == false)
        store.perform(.finish)
        wait(60)
        #expect(!store.canStartExample, "Nor beside a pause")
        store.perform(.endPause)
        wait(1)
        let real = store.run

        store.startExample()
        #expect(store.run?.isExample == true && store.hasRealDay)
        // It stays through a changed plan and a restart, and its reset makes old taps worthless.
        wait(1)
        store.perform(.start)
        let old = try #require(store.run?.token)
        store.refresh()
        store = makeStore()
        #expect(store.run?.isExample == true && store.run?.isActive == true)
        wait(1)
        store.startExample()
        let late = store.perform(.finish, for: old)
        #expect(!late && store.run?.hasBegun == false && store.run?.isExample == true)

        wait(1)
        store.closeExample()
        #expect(store.run == real && makeStore().run == real)
    }

    @Test func anExampleStaysWhenARealPlanArrives() {
        let store = makeStore()
        store.startExample()
        world.add(plan(today, [block(), block(), block()]))
        store.refresh()
        #expect(store.run?.isExample == true && store.run?.blocks.count == 4 && store.hasRealDay)
        wait(1)
        store.closeExample()
        #expect(store.run?.isExample == false && store.run?.blocks.count == 3)
    }

    @Test func aFinishedRealDayIsNeverReset() {
        world.add(plan(today, [block()]))
        let store = makeStore()
        store.perform(.start)
        wait(60)
        store.perform(.finish)
        wait(1)
        let real = store.run
        store.startExample()
        wait(1)
        store.closeExample()
        #expect(real?.phase == .finished && store.run == real)
    }

    @Test func anExampleOfYesterdayIsGone() {
        let store = makeStore()
        store.startExample()
        world.now = Self.date(27, 9)
        store.refresh()
        #expect(store.run == nil && files.isEmpty)
    }

    @Test func theExampleShowsBothKindsOfTransition() {
        let example = DayPlan.example(day: today)
        let rows = example.rows(showsSlots: false).map { row in
            switch row {
            case .anchor(let anchor, _, _): anchor.name
            case .block(let block): block.activity?.name ?? "-"
            case .pause: "Pause"
            case .slot: "?"
            }
        }
        #expect(rows == ["Frühstück", "Lernen", "Pause", "Programmieren", "Mittagessen", "Krafttraining", "Pause", "Lesen"])
    }

    @Test func aDamagedFileIsPutAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: folder.appending(path: "2026-12-26.json"))
        world.add(plan(today, [block()]))
        let store = makeStore()
        #expect(store.run?.hasBegun == false)
        #expect(files.count == 1 && files[0].contains("damaged"))
    }

    @Test func theStorageCanBeReplaced() {
        world.add(plan(today, [block(), block()]))
        let storage = MemoryStorage()
        func open() -> RunStore { RunStore(archive: storage, now: { [world] in world.now }) { [world] in world.entries[$0] } }
        let store = open()
        storage.isFull = true
        store.perform(.start)
        #expect(store.isUnsaved && store.run?.isActive == true)
        storage.isFull = false
        store.retrySaving()
        #expect(!store.isUnsaved)
        #expect(open().run == store.run)
    }
}

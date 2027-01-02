import Foundation
import Testing
@testable import PersonalOS

/// When a day is likely to happen, and that nobody's wishes get lost on the way.
@MainActor
struct ForecastTests {
    private let day = CalendarDay(id: "2027-01-02")!
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    private func at(_ time: String, _ day: String = "2027-01-02", second: Double = 0) -> Date {
        CalendarDay(id: day)!.date(at: ClockTime(id: time)!, in: berlin).addingTimeInterval(second)
    }

    private func anchor(_ start: String? = nil) -> PlanItem { .anchor(Anchor(name: "Anker", start: start.flatMap { PhaseStart(id: $0) })) }
    private func focus(_ minutes: Int, pause: Int = 15) -> PlanItem { .block(ActivityBlock(kind: .productive, durationMinutes: minutes, pauseAfterMinutes: pause)) }
    private func sport(_ buffer: Int? = nil, pause: Int = 15) -> PlanItem { .block(ActivityBlock(kind: .sport, bufferMinutes: buffer, pauseAfterMinutes: pause)) }

    private func plan(_ items: [PlanItem], on day: CalendarDay? = nil) -> DayPlan { DayPlan(day: day ?? self.day, items: items) }
    private func forecast(_ plan: DayPlan, _ run: DayRun? = nil, now: Date = .distantPast) -> DayForecast { DayForecast(plan, run: run, at: now, in: berlin) }

    /// One line per entry: the window of a block, the start of an anchor.
    private func lines(_ plan: DayPlan, _ run: DayRun? = nil, now: Date = .distantPast) -> [String] {
        let forecast = forecast(plan, run, now: now)
        return plan.items.map { item in
            switch item {
            case .anchor(let anchor): forecast.anchors[anchor.id]?.start.map { forecast.clock($0) } ?? "-"
            case .block(let block): forecast.blocks[block.id].map { forecast.text($0) } ?? "-"
            }
        }
    }

    private func hint(_ plan: DayPlan, _ index: Int, _ run: DayRun? = nil, now: Date = .distantPast, isEditing: Bool = true) -> String? {
        let forecast = forecast(plan, run, now: now)
        return forecast.anchors[plan.items[index].id].flatMap { PhaseHint($0, in: forecast, isEditing: isEditing)?.text }
    }

    // MARK: Acceptance

    @Test func twoBlocksPushTheNextAnchorAndLetItGoBack() {
        let store = DayStore(plan: plan([anchor("09:00"), focus(90), focus(90), anchor("13:00")]))
        #expect(lines(store.plan) == ["09:00", "ca. 09:00 – 10:30", "ca. 10:45 – 12:15", "13:00"])
        #expect(hint(store.plan, 3) == "Frühestens 12:15 · 45 min frei")
        #expect(hint(store.plan, 3, isEditing: false) == "45 min frei")

        func setBoth(_ minutes: Int) {
            for var block in store.plan.items.compactMap(\.block) {
                block.durationMinutes = minutes
                store.update(block)
            }
        }
        setBoth(120)
        #expect(lines(store.plan) == ["09:00", "ca. 09:00 – 11:00", "ca. 11:15 – 13:15", "13:15"])
        #expect(hint(store.plan, 3) == "Auf 13:15 verschoben · Wunschzeit 13:00")
        #expect(store.plan.items[3].anchor?.start?.id == "13:00", "The wish itself never moves")
        setBoth(90)
        #expect(lines(store.plan).last == "13:00")
    }

    @Test func theSameAfterSavingAndLoading() throws {
        let folder = URL.temporaryDirectory.appending(path: "Forecast-\(UUID().uuidString)")
        let now = at("08:00")
        func planner() -> PlannerStore { PlannerStore(archive: PlanArchive(folder: folder), now: { now }) }
        let first = planner()
        let store = first.store(for: CalendarDay(now))
        store.reset(to: [anchor("09:00"), focus(120), focus(120), anchor("13:00"), sport(90)], mode: .planning)
        store.toggleMode()
        let loaded = planner().store(for: CalendarDay(now)).plan
        #expect(loaded == store.plan)
        #expect(lines(loaded) == ["09:00", "ca. 09:00 – 11:00", "ca. 11:15 – 13:15", "13:15", "ca. 13:15 – 14:45"])
    }

    @Test func sportCountsWithItsBuffer() {
        #expect(hint(plan([anchor("13:00"), sport(), anchor("16:00")]), 2) == "Frühestens 15:00 · 1 h frei")
        #expect(hint(plan([anchor("13:00"), sport(90), anchor("16:00")]), 2) == "Frühestens 14:30 · 1 h 30 min frei")
        #expect(ActivityBlock(kind: .sport).durationMinutes == nil, "The stopwatch stays free of any plan")
        #expect(ActivityBlock(kind: .productive, bufferMinutes: 90).bufferMinutes == nil)
    }

    @Test func theRealEndOfSportMakesRoomAgain() throws {
        let day = plan([anchor("13:00"), sport(), anchor("15:30"), focus(60)])
        var run = try #require(DayRun(plan: day, at: at("13:00")))
        run.perform(.start, at: at("13:00"))
        #expect(lines(day, run, now: at("13:30"))[1] == "ca. 13:00 – 15:00")
        run.perform(.stop, at: at("14:09"))
        run.perform(.finish, at: at("14:10"))
        #expect(lines(day, run, now: at("14:10")) == ["13:00", "13:00 – 14:10", "15:30", "ca. 15:30 – 16:30"])
        #expect(hint(day, 2, run, now: at("14:10")) == "Frühestens 14:10 · 1 h 20 min frei")
        // Nothing open is ever in the past.
        #expect(hint(day, 2, run, now: at("15:40")) == "Auf 15:40 verschoben · Wunschzeit 15:30")
    }

    // MARK: Plans

    @Test func plansWithoutTimesStayWithoutTimes() throws {
        let old = plan([anchor(), focus(60), sport(), anchor(), focus(25)])
        #expect(lines(old) == ["-", "-", "-", "-", "-"])
        #expect(DayPlan.newDay().items.allSatisfy { $0.anchor?.start == nil })
        // Only from the first wish on.
        #expect(lines(plan([anchor(), focus(60), anchor("12:00"), focus(25), anchor()])) == ["-", "-", "12:00", "ca. 12:00 – 12:25", "12:25"])
    }

    @Test func whatWasStoredEarlierCanBeRead() throws {
        let id = UUID().uuidString
        let old = #"{"day":"2026-12-26","items":[{"anchor":{"_0":{"id":"\#(id)","name":"Mittag","symbol":"flag"}}},{"block":{"_0":{"id":"\#(UUID().uuidString)","kind":"sport","pauseAfterMinutes":20}}}]}"#
        let plan = try JSONDecoder().decode(DayPlan.self, from: Data(old.utf8))
        #expect(plan.items[0].anchor?.start == nil && plan.items[1].block?.bufferMinutes == nil)
        #expect(plan.items[1].block?.forecastMinutes == 120)
        // Written again it looks exactly as before, so nothing is sent for it.
        let written = String(decoding: try JSONEncoder().encode(plan), as: UTF8.self)
        #expect(!written.contains("start") && !written.contains("bufferMinutes"))
    }

    @Test func aStartIsStoredAsATimeOnTheClock() throws {
        for id in ["09:00", "00:30+1", "23:59"] { #expect(PhaseStart(id: id)?.id == id) }
        for id in ["24:00", "9", "09:00+", "09:00+0", "09:00+x", ""] { #expect(PhaseStart(id: id) == nil, "\(id)") }
        #expect(String(decoding: try JSONEncoder().encode([PhaseStart(id: "00:30+1")]), as: UTF8.self) == #"["00:30+1"]"#)
    }

    @Test func pausesCountOnceAndNeverAcrossAnAnchor() {
        #expect(lines(plan([anchor("09:00"), focus(60, pause: 30), anchor(), focus(60, pause: 45), focus(30)]))
            == ["09:00", "ca. 09:00 – 10:00", "10:00", "ca. 10:00 – 11:00", "ca. 11:45 – 12:15"])
    }

    @Test func manyBlocksEmptyPhasesAndMidnight() {
        let many = plan([anchor("08:00")] + (0..<9).map { _ in focus(90, pause: 20) } + [anchor("18:00"), anchor(), anchor("23:00"), focus(60)])
        let result = lines(many)
        // 9 × 90 and 8 × 20 minutes
        #expect(result[9] == "ca. 22:40 – 00:10 (+1)")
        #expect(result[10...] == ["00:10 (+1)", "00:10 (+1)", "00:10 (+1)", "ca. 00:10 – 01:10 (+1)"])
        #expect(hint(many, 10) == "Auf 00:10 (+1) verschoben · Wunschzeit 18:00")

        let night = plan([anchor("22:30"), sport(90), anchor("00:30+1"), focus(25)])
        #expect(lines(night) == ["22:30", "ca. 22:30 – 00:00 (+1)", "00:30 (+1)", "ca. 00:30 – 00:55 (+1)"])
        #expect(hint(night, 2) == "Frühestens 00:00 (+1) · 30 min frei")
    }

    @Test func aDelayGoesOnAcrossSeveralAnchors() {
        let plan = plan([anchor("09:00"), focus(120), anchor("10:00"), focus(60), anchor("11:30"), anchor("14:00")])
        #expect(lines(plan) == ["09:00", "ca. 09:00 – 11:00", "11:00", "ca. 11:00 – 12:00", "12:00", "14:00"])
        #expect(hint(plan, 4) == "Auf 12:00 verschoben · Wunschzeit 11:30")
        #expect(hint(plan, 5) == "Frühestens 12:00 · 2 h frei")
    }

    @Test func everyEditIsReckonedAtOnce() throws {
        let store = DayStore(plan: plan([anchor("09:00"), focus(90), focus(60), anchor("13:00")]))
        let first = try #require(store.plan.items[1].block)
        store.duplicate(first)
        #expect(lines(store.plan).last == "13:30")
        store.remove(store.plan.items[2].id)
        #expect(lines(store.plan).last == "13:00")
        store.setPause(after: first.id, minutes: 60)
        #expect(hint(store.plan, 3) == "Frühestens 12:30 · 30 min frei")
        // The 60 minutes first. The changed pause moves with its block and has nothing to follow.
        store.moveRows(from: [1], to: 4)
        #expect(lines(store.plan) == ["09:00", "ca. 09:00 – 10:00", "ca. 10:15 – 11:45", "13:00"])
        store.insert([.sport], atRow: 1)
        #expect(lines(store.plan)[1] == "ca. 09:00 – 11:00")
    }

    @Test func aNewChoiceReplacesTheWish() throws {
        let store = DayStore(plan: plan([anchor("09:00"), focus(90), anchor("10:00")]))
        let id = store.plan.items[2].id
        #expect(lines(store.plan).last == "10:30")
        store.setStart(PhaseStart(id: "11:00"), for: id)
        #expect(lines(store.plan).last == "11:00" && hint(store.plan, 2) == "Frühestens 10:30 · 30 min frei")
        store.setStart(nil, for: id)
        #expect(lines(store.plan).last == "10:30" && hint(store.plan, 2) == nil)
        store.toggleMode()
        store.setStart(PhaseStart(id: "12:00"), for: id)
        #expect(store.plan.items[2].anchor?.start == nil, "The overview changes nothing")
    }

    @Test func aTimeAloneIsTheUsersOwnPlan() throws {
        let store = DayStore()
        #expect(store.plan.isUntouched)
        store.setStart(PhaseStart(id: "09:00"), for: store.plan.items[0].id)
        #expect(!store.plan.isUntouched)
    }

    @Test func theNightOfTheClockChangeIsAnHourShorter() {
        let spring = CalendarDay(id: "2027-03-27")!
        let night = plan([anchor("23:00"), sport(240), anchor("08:00+1")], on: spring)
        // 2 o'clock is skipped.
        #expect(lines(night) == ["23:00", "ca. 23:00 – 04:00 (+1)", "08:00 (+1)"])
        // A template belongs to no date.
        let template = DayStore(plan: night, mode: .overview, isTemplate: true)
        let window = template.forecast.blocks[night.items[1].id]
        #expect(window.map { template.forecast.text($0) } == "ca. 23:00 – 03:00 (+1)")
    }

    // MARK: Templates

    @Test func templatesCarryTimesAndStayIndependent() throws {
        let library = LibraryStore()
        let source = DayStore(plan: plan([anchor("09:00"), focus(90), anchor("13:00"), sport(90)]))
        let template = try #require(library.addTemplate("Mit Zeiten", items: source.plan.items))
        let day = DayStore()
        day.apply(template)
        #expect(lines(day.plan) == lines(source.plan))
        #expect(Set(day.plan.items.map(\.id)).isDisjoint(with: template.items.map(\.id)))
        day.setStart(PhaseStart(id: "10:00"), for: day.plan.items[0].id)
        #expect(library.templates().last?.items[0].anchor?.start?.id == "09:00")
        #expect(source.plan.items[0].anchor?.start?.id == "09:00")
        #expect(library.templates().last?.items[3].block?.bufferMinutes == 90)
        let copy = day.plan.items[3].block?.duplicated()
        #expect(copy?.bufferMinutes == 90)
    }

    @Test func aTimeInASampleIsAChange() throws {
        var template = SampleCatalog.templates[0]
        #expect(template.isUntouchedSample)
        var anchor = try #require(template.items[0].anchor)
        anchor.start = PhaseStart(id: "08:00")
        template.items[0] = .anchor(anchor)
        #expect(!template.isUntouchedSample)
    }

    // MARK: Carrying out

    @Test func aLateStartMovesWhatFollows() throws {
        let day = plan([anchor("09:00"), focus(90), focus(60), anchor("12:00"), focus(30)])
        var run = try #require(DayRun(plan: day, at: at("08:00")))
        #expect(lines(day, run, now: at("09:30"))[1] == "ca. 09:00 – 10:30", "A day that hasn't begun shows its plan")
        run.perform(.start, at: at("09:40", second: 25))
        #expect(lines(day, run, now: at("09:50")) == ["09:40", "ca. 09:40 – 11:10", "ca. 11:25 – 12:25", "12:25", "ca. 12:25 – 12:55"])
        // Running over moves it further, minute by minute.
        #expect(lines(day, run, now: at("11:20"))[1...2] == ["ca. 09:40 – 11:20", "ca. 11:35 – 12:35"])
        run.perform(.finish, at: at("11:20"))
        #expect(lines(day, run, now: at("11:22"))[1...2] == ["09:40 – 11:20", "ca. 11:35 – 12:35"])
        // A pause that runs over, and one that was ended early.
        #expect(lines(day, run, now: at("11:50"))[2] == "ca. 11:50 – 12:50")
        run.perform(.endPause, at: at("11:25"))
        #expect(lines(day, run, now: at("11:25"))[2] == "ca. 11:25 – 12:25")
        // Waiting is allowed, and the wish stays.
        #expect(lines(day, run, now: at("11:45"))[2] == "ca. 11:45 – 12:45")
        #expect(run.plan.items[3].anchor?.start?.id == "12:00")
    }

    /// The phase has begun, its wish can still be corrected. That changes nothing about what happened.
    @Test func theWishOfABegunPhaseCanBeChanged() throws {
        var day = plan([anchor("09:00"), focus(60), anchor("11:00")])
        var run = try #require(DayRun(plan: day, at: at("09:00")))
        run.perform(.start, at: at("09:10"))
        var first = try #require(day.items[0].anchor)
        first.start = PhaseStart(id: "08:30")
        day.update(first)
        let phase = forecast(day, run, now: at("09:20")).anchors[first.id]
        #expect(phase?.wish == at("08:30") && phase?.start == at("09:10") && phase?.isPast == true)
        #expect(phase?.isMoved == false && phase?.freeMinutes == 0)
    }

    @Test func aDayLeftBehindGetsNoMoreTimes() throws {
        let day = plan([anchor("09:00"), focus(60), focus(60), anchor("12:00")])
        var run = try #require(DayRun(plan: day, at: at("09:00")))
        run.perform(.start, at: at("09:05"))
        run.perform(.finish, at: at("10:00"))
        run.perform(.endPause, at: at("10:10"))
        let later = at("10:00", "2027-01-09")
        #expect(lines(day, run, now: later) == ["09:05", "09:05 – 10:00", "-", "-"])
        #expect(forecast(day, run, now: later).anchors[day.items[3].id]?.wish == at("12:00"))
    }

    @Test func aBlockAcrossMidnightStaysWithItsDay() throws {
        let day = plan([anchor("23:00"), focus(90), focus(30)])
        var run = try #require(DayRun(plan: day, at: at("23:00")))
        run.perform(.start, at: at("23:10"))
        #expect(lines(day, run, now: at("00:20", "2027-01-03")) == ["23:10", "ca. 23:10 – 00:40 (+1)", "ca. 00:55 – 01:25 (+1)"])
    }

    /// A new plan reaches the iPhone, the run comes back, and both say the same. Also after a restart.
    @Test func bothDevicesAgree() throws {
        let morning = plan([anchor("09:00"), sport(), anchor("12:00"), focus(60)])
        var run = try #require(DayRun(plan: morning, at: at("09:00")))
        run.perform(.start, at: at("09:00"))
        var changed = morning
        var block = try #require(changed.items[1].block), noon = try #require(changed.items[2].anchor)
        block.bufferMinutes = 60
        noon.start = PhaseStart(id: "11:00")
        changed.update(block)
        changed.update(noon)
        let sent = try JSONDecoder().decode(PlanValue.self, from: JSONEncoder().encode(PlanValue(plan: changed))).plan
        #expect(sent == changed)
        #expect(run.adopt(sent) == .changed)
        #expect(run.adopt(sent) == .unchanged, "Nothing to send a second time")
        let received = try JSONDecoder().decode(RunValue.self, from: JSONEncoder().encode(RunValue(run: run))).run
        let now = at("09:30")
        #expect(lines(changed, received, now: now) == ["09:00", "ca. 09:00 – 10:00", "11:00", "ca. 11:00 – 12:00"])
        #expect(forecast(changed, received, now: now) == forecast(run.plan, run, now: now))
    }

    /// Time passing is no change: neither a store nor the sync hears of it.
    @Test func theClockAloneSavesNothing() throws {
        var now = at("09:00")
        let planner = PlannerStore(now: { now })
        let day = CalendarDay(now)
        var changes = 0
        let store = planner.store(for: day)
        store.reset(to: [anchor("09:00"), focus(60), focus(60)], mode: .overview)
        planner.onChange = { changes += 1 }
        var run = try #require(DayRun(plan: store.plan, at: now))
        run.perform(.start, at: now)
        try planner.adopt(run)
        #expect(store.forecastFollowsClock)
        let before = store.forecast
        now = at("10:30")
        #expect(store.forecast != before)
        #expect(changes == 0)
    }

    @Test func durationsReadShort() {
        #expect([0, 45, 60, 75, 120].map { DayForecast.duration($0) } == ["0 min", "45 min", "1 h", "1 h 15 min", "2 h"])
    }
}

import Foundation
import Testing
@testable import PersonalOS

/// What the lock screen and the Dynamic Island are told about a run.
@MainActor
struct DayActivityTests {
    private let start = Date(timeIntervalSince1970: 1_798_300_000)
    private let library = LibraryStore()
    private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func makeRun(_ blocks: ActivityBlock...) throws -> DayRun {
        try #require(DayRun(plan: DayPlan(day: CalendarDay(id: "2026-12-26")!, items: blocks.map(PlanItem.block)), at: start))
    }

    private func state(_ run: DayRun) -> DayActivityAttributes.ContentState? { .init(run, library: library) }

    @Test func aFocusBlockAndItsPause() throws {
        let first = ActivityBlock(kind: .productive, durationMinutes: 25, pauseAfterMinutes: 5)
        let second = ActivityBlock(kind: .sport)
        var run = try makeRun(first, second)
        #expect(state(run) == nil, "Nothing is shown before the first start")
        run.perform(.start, at: start)
        #expect(run.hasJustStarted)
        #expect(state(run)?.phase == .focus && state(run)?.start == start && state(run)?.end == after(1500))
        run.perform(.finish, at: after(1600))
        #expect(state(run)?.phase == .pause && state(run)?.end == after(1900) && state(run)?.next == "Sport")
        run.perform(.endPause, at: after(1700))
        #expect(state(run)?.phase == .ready && !run.hasJustStarted, "Ending a pause starts nothing")
    }

    @Test func interruptionsAreLeftOutOfTheTime() throws {
        var run = try makeRun(ActivityBlock(kind: .sport))
        run.perform(.start, at: start)
        run.perform(.stop, at: after(100))
        #expect(state(run)?.phase == .stopped && state(run)?.recorded == 100)
        run.perform(.resume, at: after(500))
        // 100 seconds are on the clock already.
        #expect(state(run)?.phase == .sport && state(run)?.start == after(400) && !run.hasJustStarted)
        run.perform(.stop, at: after(600))
        #expect(state(run)?.recorded == 200)
        run.perform(.finish, at: after(700))
        #expect(state(run) == nil)
    }

    @Test func everyStateHasItsOwnToken() throws {
        var run = try makeRun(ActivityBlock(kind: .sport), ActivityBlock(kind: .productive))
        var tokens = [run.token]
        for (index, step) in [DayRun.Step.start, .stop, .resume, .stop, .finish, .endPause, .start, .finish].enumerated() {
            run.perform(step, at: after(Double(index)))
            tokens.append(run.token)
        }
        #expect(Set(tokens).count == tokens.count)
        // The same after a restart.
        let restored = try JSONDecoder().decode(DayRun.self, from: JSONEncoder().encode(run))
        #expect(restored.token == run.token)
    }

    @Test func theTimeCountsUpToTheTap() throws {
        var now = start
        let plan = DayPlan(day: CalendarDay(start), items: [.block(ActivityBlock(kind: .sport)), .block(ActivityBlock(kind: .productive))])
        let runs = RunStore(now: { now }) { _ in DayEntry(status: .planned, plan: plan) }
        #expect(runs.perform(.start))
        let running = try #require(runs.run?.token)
        // The app needed two seconds to wake up.
        now = after(102)
        let offset = now.timeIntervalSinceNow
        #expect(runs.perform(.stop, for: running, tapped: after(100).addingTimeInterval(-offset)))
        let seconds = try #require(runs.run.flatMap(state)?.recorded)
        #expect(abs(seconds - 100) < 0.5)
        // The same tap again and one that comes too late change nothing.
        let stopped = runs.run
        now = after(110)
        #expect(!runs.perform(.stop, for: running) && !runs.perform(.finish, for: running))
        #expect(runs.run == stopped)
    }

    @Test func sportShowsItsActivity() throws {
        let strength = Activity(id: "strength", name: "Krafttraining", symbol: "dumbbell")
        var run = try makeRun(ActivityBlock(kind: .sport, activity: strength), ActivityBlock(kind: .sport))
        run.perform(.start, at: start)
        #expect(state(run)?.symbol == "dumbbell")
        // An activity from an earlier version knows no symbol.
        let old = #"{"phase":"sport","title":"Sport","isSport":true,"recorded":0,"token":""}"#
        #expect(try JSONDecoder().decode(DayActivityAttributes.ContentState.self, from: Data(old.utf8)).symbol == nil)
    }

    @Test func theDisplayIsRedrawnWhenItsLayoutChanges() throws {
        var run = try makeRun(ActivityBlock(kind: .sport))
        run.perform(.start, at: start)
        #expect(state(run)?.nextRedraw(after: after(10)) == after(3600))
        #expect(state(run)?.nextRedraw(after: after(3600)) == after(36000))
        run.perform(.stop, at: after(20))
        #expect(state(run)?.nextRedraw(after: after(30)) == nil)
    }

    @Test func thePlannedTimeIsRedrawnBeforeItsLastMinutesAndAtItsEnd() throws {
        var run = try makeRun(ActivityBlock(kind: .productive, durationMinutes: 25))
        run.perform(.start, at: start)
        #expect(state(run)?.nextRedraw(after: after(10)) == after(22.5 * 60))
        #expect(state(run)?.isNearEnd(at: after(10)) == false)
        #expect(state(run)?.isNearEnd(at: after(22.5 * 60)) == true)
        #expect(state(run)?.nextRedraw(after: after(22.5 * 60)) == after(25 * 60))
        #expect(state(run)?.nextRedraw(after: after(25 * 60)) == nil)
    }

    @Test func theStepsHaveTheNamesTheAppUses() {
        for step in [DayActivityStep.stop, .resume, .finish, .endPause] {
            #expect(DayRun.Step(rawValue: step.rawValue) != nil)
        }
    }
}

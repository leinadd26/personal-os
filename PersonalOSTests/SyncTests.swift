import Foundation
import Testing
@testable import PersonalOS

private let today = CalendarDay(id: "2026-12-26")!
private let start = Date(timeIntervalSince1970: 1_798_300_000)
private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

private func block(_ kind: BlockKind = .productive, _ minutes: Int? = nil, pause: Int = 15) -> ActivityBlock {
    ActivityBlock(kind: kind, durationMinutes: minutes, pauseAfterMinutes: pause)
}

private func plan(_ blocks: ActivityBlock...) -> DayPlan { DayPlan(day: today, items: blocks.map(PlanItem.block)) }

/// What a changed plan does to a day that is being carried out.
struct PlanAdoptionTests {
    @Test func whatHasBegunStaysAndTheRestFollowsTheNewPlan() throws {
        let done = block(.productive, 25), running = block(.sport), old = block(.productive, 45)
        var run = try #require(DayRun(plan: plan(done, running, old), at: start))
        run.perform(.start, at: start)
        run.perform(.finish, at: after(1500))
        run.perform(.endPause, at: after(1600))
        run.perform(.start, at: after(1700))
        let phase = run.phase, completions = run.completions, changedAt = run.changedAt

        var longer = done, changed = old
        longer.durationMinutes = 90
        changed.durationMinutes = 60
        let new = block(.productive, 10)
        #expect(run.adopt(plan(longer, running, new, changed)) == .changed)
        #expect(run.phase == phase && run.completions == completions && run.changedAt == changedAt)
        #expect(run.blocks == [done, running, new, changed])
        // Taking it over again changes nothing.
        #expect(run.adopt(plan(longer, running, new, changed)) == .unchanged)
    }

    @Test func aRunningBlockSurvivesBeingRemoved() throws {
        let running = block(.sport), next = block()
        var run = try #require(DayRun(plan: plan(running, next), at: start))
        run.perform(.start, at: start)
        let other = block()
        #expect(run.adopt(plan(next, other)) == .changed)
        #expect(run.blocks.map(\.id) == [running.id, next.id, other.id])
        #expect(run.isActive)
        run.perform(.stop, at: after(60))
        run.perform(.finish, at: after(60))
        #expect(run.blockAfterPause == next)
    }

    @Test func aRunningPauseKeepsItsTimeAndLeadsOnlyToReady() throws {
        let first = block(pause: 10), replaced = block(), new = block()
        var run = try #require(DayRun(plan: plan(first, replaced), at: start))
        run.perform(.start, at: start)
        run.perform(.finish, at: after(600))
        #expect(run.adopt(plan(first, new)) == .changed)
        #expect(run.phase == .pause(after: first.id, since: after(600)))
        #expect(run.pauseMinutes == 10)
        run.perform(.endPause, at: after(700))
        #expect(run.phase == .ready(new.id) && !run.isMeasuring)
    }

    @Test func aWaitingDayMovesToTheNextBlockAndAFinishedOneGoesOn() throws {
        let first = block(), second = block(), third = block()
        var run = try #require(DayRun(plan: plan(first, second), at: start))
        run.perform(.start, at: start)
        run.perform(.finish, at: after(60))
        run.perform(.endPause, at: after(70))
        #expect(run.adopt(plan(first, third, second)) == .changed)
        #expect(run.phase == .ready(third.id))
        #expect(run.adopt(plan(first)) == .changed)
        #expect(run.phase == .finished)
        #expect(run.adopt(plan(first, second)) == .changed)
        #expect(run.phase == .ready(second.id))
    }

    @Test func aDayThatHasNotBegunFollowsItsPlan() throws {
        var run = try #require(DayRun(plan: plan(block()), at: start))
        let new = block()
        #expect(run.adopt(plan(new)) == .changed)
        #expect(run.phase == .ready(new.id) && !run.hasBegun)
    }

    @Test func anUnrelatedPlanWaitsForADecision() throws {
        let running = block(), new = block()
        var run = try #require(DayRun(plan: plan(running, block()), at: start))
        run.perform(.start, at: start)
        let before = run
        #expect(run.adopt(plan(new)) == .unclear)
        #expect(run == before)
        run.declinedPlan = plan(new)
        #expect(run.adopt(plan(new)) == .unchanged)
        run.declinedPlan = nil
        #expect(run.adopt(plan(new), evenIfUnclear: true) == .changed)
        #expect(run.blocks.map(\.id) == [running.id, new.id] && run.isActive)
    }

    @Test func progressIsReadPerBlock() throws {
        let first = block(.sport), second = block()
        var run = try #require(DayRun(plan: plan(first, second), at: start))
        #expect(run.progress(of: first.id) == nil)
        run.perform(.start, at: start)
        #expect(run.progress(of: first.id) == .running(since: start))
        run.perform(.stop, at: after(90))
        #expect(run.progress(of: first.id) == .stopped(90))
        run.perform(.finish, at: after(500))
        #expect(run.progress(of: first.id) == .ended(90))
        #expect(run.pauseStart(after: first.id) == after(500) && run.progress(of: second.id) == nil)
    }
}

/// Two devices, wired like the app, on one server in memory.
@MainActor
struct SyncTests {
    private final class Clock { var now = start }

    @MainActor
    private final class Device {
        let planner: PlannerStore
        let library: LibraryStore
        let runs: RunStore?
        let todos: TodoStore
        let backend: MemoryBackend
        let sync: SyncStore

        init(_ kind: DeviceValue.Kind, server: MemoryServer, folder: URL, clock: Clock) {
            let folder = folder.appending(path: kind.rawValue)
            let now = { clock.now }
            let runArchive = RunArchive(folder: folder.appending(path: "Runs"))
            let planner = PlannerStore(
                archive: PlanArchive(folder: folder.appending(path: "Plans")),
                runs: kind == .iPad ? runArchive : RunArchive.none,
                now: now
            )
            library = LibraryStore(archive: LibraryArchive(folder: folder.appending(path: "Library")))
            runs = kind == .iPhone ? RunStore(archive: runArchive, now: now) { planner.entries[$0] } : nil
            todos = TodoStore(archive: TodoArchive(folder: folder.appending(path: "Todos")), now: now)
            backend = MemoryBackend(server: server)
            sync = SyncStore(
                backend: backend, folder: folder.appending(path: "Sync"), deviceID: kind.rawValue, name: kind.rawValue, kind: kind,
                // Tests synchronise by hand.
                delay: .seconds(3600), now: now,
                lanes: SyncStore.appLanes(planner: planner, library: library, runs: runs, todos: todos)
            )
            self.planner = planner
            planner.onChange = { [sync] in sync.noteChange() }
            library.onChange = { [sync] in sync.noteChange() }
            runs?.onChange = { [sync] in sync.noteChange() }
            todos.onChange = { [sync] in sync.noteChange() }
            sync.onOpen = { [todos] in todos.use(account: $0) }
        }
    }

    private let server = MemoryServer()
    private let clock = Clock()
    private let folder = URL.temporaryDirectory.appending(path: "SyncTests-\(UUID().uuidString)")
    private var day: CalendarDay { CalendarDay(clock.now) }

    private func device(_ kind: DeviceValue.Kind) -> Device { Device(kind, server: server, folder: folder, clock: clock) }

    private func dayPlan(_ blocks: ActivityBlock...) -> DayPlan { DayPlan(day: day, items: blocks.map(PlanItem.block)) }

    /// As the user confirms a plan on the iPad.
    private func confirm(_ plan: DayPlan, on device: Device) {
        let store = device.planner.store(for: plan.day)
        store.reset(to: plan.items, mode: .overview)
        device.planner.adopt(plan)
        device.sync.noteChange()
    }

    private func revision(_ table: SyncTable, _ key: String) -> Int? { server.records(in: table)[key]?.revision }

    @Test func aConfirmedPlanReachesThePhoneAndItsProgressComesBack() async throws {
        let pad = device(.iPad), phone = device(.iPhone)
        await pad.sync.resume()
        let first = block(.sport), second = block()
        confirm(dayPlan(first, second), on: pad)
        #expect(pad.sync.pendingCount == 1)
        await pad.sync.synchronize()
        #expect(pad.sync.pendingCount == 0 && pad.sync.lastSync == clock.now && pad.sync.problem == nil)

        await phone.sync.resume()
        let runs = try #require(phone.runs)
        #expect(runs.run?.blocks == [first, second])
        #expect(server.records(in: .runs).isEmpty, "Only looking at a day is no progress")
        runs.perform(.start)
        clock.now += 60
        await phone.sync.synchronize()
        await pad.sync.synchronize()
        #expect(pad.planner.runs[day]?.progress(of: first.id) == .running(since: start))
        #expect(pad.planner.store(for: day).run == runs.run)
    }

    @Test func repeatedPassesWriteNothingTwice() async {
        let pad = device(.iPad), phone = device(.iPhone)
        await pad.sync.resume()
        confirm(dayPlan(block()), on: pad)
        await pad.sync.synchronize()
        await phone.sync.resume()
        phone.runs?.perform(.start)
        await phone.sync.synchronize()
        let writes = (pad.backend.writeCount, phone.backend.writeCount)
        for _ in 0..<3 {
            await pad.sync.synchronize()
            await phone.sync.synchronize()
        }
        #expect(pad.backend.writeCount == writes.0 && phone.backend.writeCount == writes.1)
        #expect(revision(.plans, day.id) == 1 && revision(.runs, day.id) == 1)
    }

    /// The iPhone starts a block offline while the iPad changes the plan.
    @Test func anActualStartCountsMoreThanAChangeMadeMeanwhile() async throws {
        let pad = device(.iPad), phone = device(.iPhone)
        let first = block(.productive, 25), second = block(), third = block()
        await pad.sync.resume()
        confirm(dayPlan(first, second), on: pad)
        await pad.sync.synchronize()
        await phone.sync.resume()

        phone.backend.failure = .offline
        let runs = try #require(phone.runs)
        runs.perform(.start)
        await phone.sync.synchronize()
        #expect(phone.sync.problem == .offline && phone.sync.pendingCount == 1 && phone.sync.needsAttention)
        let phase = runs.run?.phase

        confirm(dayPlan(third, second), on: pad)
        await pad.sync.synchronize()
        phone.backend.failure = nil
        await phone.sync.synchronize()
        #expect(runs.run?.phase == phase)
        #expect(runs.run?.blocks.map(\.id) == [first.id, third.id, second.id])
        #expect(phone.sync.pendingCount == 0 && phone.sync.problem == nil && phone.sync.conflicts.isEmpty)

        await pad.sync.synchronize()
        #expect(pad.planner.runs[day] == runs.run)
        #expect(pad.planner.entries[day]?.confirmedPlan == dayPlan(third, second), "The plan itself stays as confirmed")
    }

    @Test func offlineStepsSurviveARestart() async {
        let pad = device(.iPad)
        await pad.sync.resume()
        confirm(dayPlan(block()), on: pad)
        await pad.sync.synchronize()
        var phone = device(.iPhone)
        await phone.sync.resume()
        phone.backend.failure = .offline
        phone.runs?.perform(.start)
        await phone.sync.synchronize()

        phone = device(.iPhone)
        #expect(phone.runs?.run?.isActive == true)
        await phone.sync.resume()
        #expect(revision(.runs, day.id) == 1)
    }

    @Test func aDraftStaysOnTheDevice() async {
        let pad = device(.iPad)
        await pad.sync.resume()
        let first = block()
        confirm(dayPlan(first), on: pad)
        await pad.sync.synchronize()
        let store = pad.planner.store(for: day)
        store.toggleMode()
        store.append(.productive)
        #expect(pad.planner.entries[day]?.status == .draft)
        #expect(pad.planner.entries[day]?.confirmedPlan == dayPlan(first))
        #expect(pad.sync.pendingCount == 0)
        await pad.sync.synchronize()
        #expect(revision(.plans, day.id) == 1)
        store.toggleMode()
        await pad.sync.synchronize()
        #expect(revision(.plans, day.id) == 2)
    }

    @Test func aLostAnswerIsNoConflict() async {
        let pad = device(.iPad)
        await pad.sync.resume()
        let first = block()
        confirm(dayPlan(first), on: pad)
        pad.backend.failure = .lostAnswer
        await pad.sync.synchronize()
        #expect(pad.sync.problem == .offline && revision(.plans, day.id) == 1)
        // Changed again before the next attempt.
        confirm(dayPlan(first, block()), on: pad)
        await pad.sync.synchronize()
        #expect(pad.sync.conflicts.isEmpty && pad.sync.pendingCount == 0 && revision(.plans, day.id) == 2)
    }

    @Test func aForeignChangeIsNeverOverwritten() async throws {
        let pad = device(.iPad)
        await pad.sync.resume()
        let mine = dayPlan(block()), theirs = dayPlan(block())
        confirm(mine, on: pad)
        _ = server.write(try JSONEncoder().encode(PlanValue(plan: theirs)), to: day.id, in: .plans, after: nil)
        await pad.sync.synchronize()
        let conflict = try #require(pad.sync.conflicts.first)
        #expect(conflict.key == day.id && pad.sync.needsAttention)
        #expect(pad.planner.entries[day]?.plan == mine && revision(.plans, day.id) == 1)

        await pad.sync.resolve(conflict, keepingLocal: true)
        #expect(pad.sync.conflicts.isEmpty && revision(.plans, day.id) == 2)
        let stored = try #require(server.records(in: .plans)[day.id].flatMap { PlanValue.read($0.payload) })
        #expect(stored.plan == mine)
    }

    @Test func theOtherVersionCanBeChosen() async throws {
        let pad = device(.iPad)
        await pad.sync.resume()
        let theirs = dayPlan(block())
        confirm(dayPlan(block()), on: pad)
        _ = server.write(try JSONEncoder().encode(PlanValue(plan: theirs)), to: day.id, in: .plans, after: nil)
        await pad.sync.synchronize()
        await pad.sync.resolve(try #require(pad.sync.conflicts.first), keepingLocal: false)
        #expect(pad.planner.entries[day]?.plan == theirs && revision(.plans, day.id) == 1)
    }

    @Test func theFirstSynchronisationKeepsBothSides() async throws {
        // The iPad was in use before, and the server knows another day already.
        let other = DayPlan(day: day.adding(days: 1), items: [.block(block())])
        _ = server.write(try JSONEncoder().encode(PlanValue(plan: other)), to: other.day.id, in: .plans, after: nil)
        let pad = device(.iPad)
        confirm(dayPlan(block()), on: pad)
        pad.library.addActivity("Klavier", kind: .productive)
        await pad.sync.resume()
        #expect(Set(server.records(in: .plans).keys) == [day.id, other.day.id])
        #expect(pad.planner.entries[other.day]?.plan == other)
        // The examples every device brings along are not sent.
        #expect(server.records(in: .activities).count == 1)
        #expect(server.records(in: .workspaces).isEmpty && server.records(in: .templates).isEmpty)

        let phone = device(.iPhone)
        await phone.sync.resume()
        #expect(phone.library.library.activities.contains(where: { $0.activity.name == "Klavier" }))
        #expect(phone.planner.entries.count == 2)
    }

    @Test func theExampleDayIsNeverSent() async {
        let phone = device(.iPhone)
        await phone.sync.resume()
        phone.runs?.startExample()
        phone.runs?.perform(.start)
        await phone.sync.synchronize()
        #expect(phone.sync.pendingCount == 0 && server.records(in: .runs).isEmpty)
    }

    @Test func aNewerFormatIsLeftAlone() async {
        _ = server.write(Data(#"{"version":99}"#.utf8), to: day.id, in: .plans, after: nil)
        let pad = device(.iPad)
        confirm(dayPlan(block()), on: pad)
        await pad.sync.resume()
        #expect(pad.sync.needsUpdate && revision(.plans, day.id) == 1)
        #expect(pad.planner.entries[day] != nil)
    }

    @Test func anExpiredSessionKeepsEverythingUsable() async throws {
        let phone = device(.iPhone)
        phone.planner.adopt(dayPlan(block()))
        phone.runs?.refresh()
        await phone.sync.resume()
        phone.backend.failure = .expired
        phone.runs?.perform(.start)
        await phone.sync.synchronize()
        #expect(phone.sync.account == nil && phone.sync.problem == .signedOut)
        #expect(phone.runs?.run?.isActive == true)

        phone.backend.failure = nil
        try await phone.sync.signIn(email: "test@example.com", password: MemoryBackend.password)
        #expect(phone.sync.pendingCount == 0 && revision(.runs, day.id) == 1)
    }

    @Test func aWrongPasswordChangesNothing() async {
        let pad = Device(.iPad, server: server, folder: folder, clock: clock)
        await #expect(throws: SyncError.wrongCredentials) {
            try await pad.sync.signIn(email: "test@example.com", password: "falsch")
        }
        #expect(pad.sync.account == nil)
    }

    @Test func devicesAreRegisteredOnce() async {
        let pad = device(.iPad), phone = device(.iPhone)
        await pad.sync.resume()
        await phone.sync.resume()
        await pad.sync.synchronize()
        #expect(server.records(in: .devices).count == 2)
        #expect(pad.sync.otherDevices.map(\.name) == ["iPhone"])
        #expect(pad.sync.otherDevices.first?.isConnected == false, "Registered is not connected")
    }

    /// A tap that was offered for an earlier state, as on the lock screen.
    @Test func anOldTapReachesNothingElse() throws {
        let phone = device(.iPhone)
        phone.planner.adopt(dayPlan(block(.sport), block(.sport)))
        let runs = try #require(phone.runs)
        runs.refresh()
        runs.perform(.start)
        let offered = try #require(runs.run?.token)
        clock.now += 60
        let first = runs.perform(.stop, for: offered)
        clock.now += 60
        let second = runs.perform(.finish, for: offered)
        #expect(first && !second)
        #expect(runs.run?.isActive == true && runs.run?.completions.isEmpty == true)
    }

    // MARK: To-dos

    private func add(_ title: String, _ time: ClockTime? = nil, on device: Device) {
        var draft = TodoDraft(day: day)
        (draft.title, draft.time) = (title, time)
        #expect(device.todos.save(draft))
    }

    private func pair() async -> (Device, Device) {
        let pad = device(.iPad), phone = device(.iPhone)
        await pad.sync.resume()
        await phone.sync.resume()
        return (pad, phone)
    }

    private func exchange(_ devices: Device...) async {
        for _ in 0..<2 { for device in devices { await device.sync.synchronize() } }
    }

    @Test func aTodoArrivesWithoutItsDraftPlan() async {
        let (pad, phone) = await pair()
        pad.planner.store(for: day).append(.productive)
        add("Wäsche aufhängen", on: pad)
        await exchange(pad, phone)
        #expect(phone.todos.day(day).open.map(\.title) == ["Wäsche aufhängen"])
        #expect(phone.runs?.run == nil && server.records(in: .plans).isEmpty)
        let writes = pad.backend.writeCount + phone.backend.writeCount
        await exchange(pad, phone)
        #expect(pad.backend.writeCount + phone.backend.writeCount == writes, "Nothing echoes")
    }

    /// Both offline, both tick it off, both restart.
    @Test func tickedOffOnBothDevicesCountsOnce() async throws {
        var (pad, phone) = await pair()
        pad.todos.addRoutine("Handtuch wechseln")
        let id = try #require(pad.todos.currentRoutine?.id)
        pad.todos.setRule(id, RepeatRule(unit: .day, count: 4))
        pad.todos.setBasis(id, .completion)
        add("Müll", on: pad)
        await exchange(pad, phone)
        pad.backend.failure = .offline
        phone.backend.failure = .offline
        for device in [pad, phone] {
            clock.now += 60
            for entry in device.todos.day(day).open { device.todos.setDone(entry, true) }
            await device.sync.synchronize()
        }
        pad = device(.iPad)
        phone = device(.iPhone)
        await pad.sync.resume()
        await phone.sync.resume()
        await exchange(pad, phone)
        #expect(pad.sync.conflicts.isEmpty && phone.sync.conflicts.isEmpty && pad.sync.pendingCount + phone.sync.pendingCount == 0)
        #expect(server.records(in: .routineCompletions).count == 1)
        for device in [pad, phone] {
            #expect(device.todos.due(device.todos.book.routines[id]!) == day.adding(days: 4))
            #expect(device.todos.day(day).done.count == 2 && device.todos.day(day).openCount == 0)
        }
        // The same moment on both. Only when each of them last changed it may differ.
        #expect(pad.todos.book.todos.mapValues(\.completion) == phone.todos.book.todos.mapValues(\.completion))
        #expect(pad.todos.book.completions.mapValues(\.at) == phone.todos.book.completions.mapValues(\.at))

        // Taken back on one of them, for both
        let done = try #require(phone.todos.day(day).done.first { $0.isRoutine })
        clock.now += 60
        phone.todos.setDone(done, false)
        await exchange(phone, pad)
        #expect(pad.todos.due(pad.todos.book.routines[id]!) == day)
    }

    @Test func changesToTheSameTodoAreJoined() async throws {
        let (pad, phone) = await pair()
        add("Anrufen", on: pad)
        await exchange(pad, phone)
        let id = try #require(pad.todos.book.todos.keys.first)
        var title = TodoDraft(try #require(pad.todos.book.todos[id])), time = TodoDraft(try #require(phone.todos.book.todos[id]))
        title.title = "Oma anrufen"
        time.time = ClockTime(hour: 23, minute: 59)
        #expect(pad.todos.save(title))
        clock.now += 1
        #expect(phone.todos.save(time))
        await exchange(pad, phone)
        for device in [pad, phone] {
            #expect(device.todos.book.todos[id]?.title == "Oma anrufen" && device.todos.book.todos[id]?.time == time.time)
        }
        // Deleted here, changed there: it stays deleted. Until that is undone.
        pad.todos.remove(id)
        title = TodoDraft(try #require(phone.todos.book.todos[id]))
        title.title = "Opa anrufen"
        #expect(phone.todos.save(title))
        await exchange(pad, phone)
        #expect(pad.todos.day(day).isEmpty && phone.todos.day(day).isEmpty)
        pad.todos.undoRemoval()
        await exchange(pad, phone)
        #expect(phone.todos.day(day).open.map(\.title) == ["Opa anrufen"] && pad.todos.day(day).open.map(\.title) == ["Opa anrufen"])
    }

    @Test func withoutTheNewTablesEverythingElseGoesOn() async {
        server.missingTables = Set(SyncTable.added)
        let (pad, phone) = await pair()
        confirm(dayPlan(block()), on: pad)
        add("Wartet", on: pad)
        await exchange(pad, phone)
        #expect(phone.runs?.run != nil && pad.sync.problem == nil && pad.sync.pendingCount == 0)
        #expect(pad.sync.missingTables == Set(SyncTable.added) && pad.sync.needsAttention && !phone.sync.needsAttention)
        // As soon as they exist, what has waited is sent.
        server.missingTables = []
        await exchange(pad, phone)
        #expect(phone.todos.day(day).open.map(\.title) == ["Wartet"] && pad.sync.missingTables.isEmpty && !pad.sync.needsAttention)
    }
}

import SwiftUI

/// Start states for UI tests and screenshots, e.g. `-scenario overview`.
/// Release builds always start with what is stored on the device.
enum LaunchScenario: String {
    case empty
    case filled
    case overview
    /// A draft with times: two blocks from 09:00, sport at 13:00, an evening at 16:00.
    case timed
    /// Days with very different contents, for the calendar.
    case month
    /// A finished plan with many blocks, long names and missing values, for the iPhone.
    case long
    /// A finished plan the iPhone is in the middle of.
    case progress
    /// Saves for real, but apart from the device's own plans. `-resetPlans YES` starts from scratch.
    case stored

    @MainActor
    static func makeSetup() -> Setup {
        #if DEBUG
        // `-onboarding YES` starts like on a new device.
        if UserDefaults.standard.string(forKey: "scenario") != nil {
            return Setup(defaults: nil, hasData: !UserDefaults.standard.bool(forKey: "onboarding"))
        }
        #endif
        return Setup(defaults: .standard, hasData: Setup.hasData())
    }

    @MainActor
    static func makePlanner() -> PlannerStore {
        #if DEBUG
        if let scenario = UserDefaults.standard.string(forKey: "scenario").flatMap({ LaunchScenario(rawValue: $0) }) {
            return scenario.planner
        }
        #endif
        // On the iPhone the runs belong to the run store.
        let runs: any RunStorage = UIDevice.current.userInterfaceIdiom == .phone ? RunArchive.none : AppStorages.device.runs
        return PlannerStore(archive: AppStorages.device.plans, runs: runs)
    }

    @MainActor
    static func makeLibrary() -> LibraryStore {
        #if DEBUG
        if let scenario = UserDefaults.standard.string(forKey: "scenario").flatMap({ LaunchScenario(rawValue: $0) }) {
            return scenario.library
        }
        #endif
        return LibraryStore(archive: AppStorages.device.library)
    }

    @MainActor
    static func makeRuns(planner: PlannerStore) -> RunStore {
        let entry = { (day: CalendarDay) in planner.entries[day] }
        #if DEBUG
        if let scenario = UserDefaults.standard.string(forKey: "scenario").flatMap({ LaunchScenario(rawValue: $0) }) {
            let archive = RunArchive(folder: scenario == .stored ? testFolder("TestRuns") : nil)
            return RunStore(archive: archive, now: clock, entry: entry)
        }
        #endif
        return RunStore(archive: AppStorages.device.runs, entry: entry)
    }

    @MainActor
    static func makeTodos() -> TodoStore {
        #if DEBUG
        if let scenario = UserDefaults.standard.string(forKey: "scenario").flatMap({ LaunchScenario(rawValue: $0) }) {
            let archive = TodoArchive(folder: scenario == .stored ? testFolder("TestTodos") : nil)
            return TodoStore(archive: archive, sample: todoSample, now: clock)
        }
        #endif
        return TodoStore(archive: TodoArchive.device)
    }

    /// Tests never ask the system. `-reminders allowed|denied|undecided` says what it would answer.
    @MainActor
    static func makeReminderCenter() -> any ReminderCenter {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "scenario") != nil {
            let answer = UserDefaults.standard.string(forKey: "reminders").flatMap { ReminderPermission(rawValue: $0) }
            return MemoryReminderCenter(permission: answer ?? .allowed)
        }
        #endif
        return SystemReminderCenter()
    }

    /// One connection for everything, because there is one session.
    @MainActor
    static func makeBackend(isPhone: Bool) -> any SyncBackend & PCBackend {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "scenario") != nil { return testBackend(besides: isPhone ? .iPhone : .iPad) }
        #endif
        return SupabaseBackend()
    }

    @MainActor
    static func makePCs(backend: any PCBackend) -> PCStore {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "scenario") != nil { return PCStore(backend: backend) }
        #endif
        return PCStore(backend: backend, folder: URL.applicationSupportDirectory.appending(path: "Sync"))
    }

    @MainActor
    static func makeSync(backend: any SyncBackend, planner: PlannerStore, library: LibraryStore, runs: RunStore?, todos: TodoStore) -> SyncStore {
        let lanes = SyncStore.appLanes(planner: planner, library: library, runs: runs, todos: todos)
        let kind: DeviceValue.Kind = runs == nil ? .iPad : .iPhone
        #if DEBUG
        if UserDefaults.standard.string(forKey: "scenario") != nil {
            return SyncStore(backend: backend, folder: nil, deviceID: "test", name: kind.rawValue, kind: kind, lanes: lanes)
        }
        #endif
        return SyncStore(
            backend: backend,
            folder: URL.applicationSupportDirectory.appending(path: "Sync"),
            deviceID: DeviceIdentity.load(),
            name: UIDevice.current.name,
            kind: kind,
            lanes: lanes
        )
    }

    #if DEBUG
    @MainActor private static var returns = 0
    #endif

    /// `-capture YES` stands in for the Action Button: every return to the app asks for the quick entry.
    @MainActor
    static func pressControl() {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "capture") { Task { _ = try? await NewTodoIntent().perform() } }
        // `-widgetTap 2` stands in for a tap on the widget, from the second return on.
        returns += 1
        let first = UserDefaults.standard.integer(forKey: "widgetTap")
        if first > 0, returns >= first { AppModel.shared.desk.showList() }
        #endif
    }

    /// `-appearance light|dark` forces an appearance in debug builds; otherwise the system decides.
    static var forcedColorScheme: ColorScheme? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "appearance") {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
        #else
        return nil
        #endif
    }

    /// `-animationSpeed 0.2` slows down Planning ↔ Overview in debug builds, to review it frame by frame.
    static var animationSpeed: Double {
        #if DEBUG
        let speed = UserDefaults.standard.double(forKey: "animationSpeed")
        return speed > 0 ? speed : 1
        #else
        return 1
        #endif
    }

    /// How long a deletion can be undone. `-undoSeconds 12` gives slow simulators more time.
    static var undoSeconds: Double {
        #if DEBUG
        let seconds = UserDefaults.standard.double(forKey: "undoSeconds")
        return seconds > 0 ? seconds : 5
        #else
        return 5
        #endif
    }
}

#if DEBUG
extension LaunchScenario {
    @MainActor
    var planner: PlannerStore {
        let clock = Self.clock
        let today = CalendarDay(clock())
        switch self {
        case .empty:
            return PlannerStore(now: clock)
        case .filled:
            return PlannerStore(samples: [DayEntry(status: .draft, plan: .sample(day: today))], now: clock)
        case .overview:
            return PlannerStore(samples: [DayEntry(status: .planned, plan: .sample(day: today))], now: clock)
        case .timed:
            return PlannerStore(samples: [DayEntry(status: .draft, plan: .timed(day: today))], now: clock)
        case .month:
            return PlannerStore(samples: Self.sampleMonth(around: today), now: clock)
        case .long:
            return PlannerStore(samples: [DayEntry(status: .planned, plan: Self.longPlan(today))], now: clock)
        case .progress:
            let planner = PlannerStore(samples: [DayEntry(status: .planned, plan: .sample(day: today))], now: clock)
            if let entry = planner.entries[today], var run = DayRun(plan: entry.plan, at: clock()) {
                let steps: [(DayRun.Step, TimeInterval)] = [
                    (.start, -9000), (.finish, -3780), (.endPause, -2600), (.start, -2500), (.finish, -700), (.start, -600),
                ]
                for (step, offset) in steps { run.perform(step, at: clock().addingTimeInterval(offset)) }
                try? planner.adopt(run)
            }
            return planner
        case .stored:
            return PlannerStore(archive: PlanArchive(folder: Self.testFolder("TestPlans")), now: clock)
        }
    }

    @MainActor
    var library: LibraryStore {
        if self == .stored {
            return LibraryStore(archive: LibraryArchive(folder: Self.testFolder("TestLibrary")))
        }
        var samples = SampleCatalog.library
        samples.templates.append(Self.fullTemplate)
        return LibraryStore(samples: samples)
    }

    /// `-pc ready|active|changed|locked|offline|unknown|partial|silent|none` adds a PC, see `MemoryPC`.
    /// `-sync connected|offline` signs the test account in on a server in memory. Otherwise it is signed out.
    private static func testBackend(besides kind: DeviceValue.Kind) -> MemoryBackend {
        let mode = UserDefaults.standard.string(forKey: "sync")
        let server = MemoryServer()
        if UserDefaults.standard.bool(forKey: "missingTables") { server.missingTables = Set(SyncTable.added) }
        let other = DeviceValue(name: kind == .iPad ? "iPhone" : "iPad", kind: kind == .iPad ? .iPhone : .iPad, seenAt: .now.addingTimeInterval(-7200))
        if let payload = try? JSONEncoder().encode(other) { _ = server.write(payload, to: "other", in: .devices, after: nil) }
        let desk = UserDefaults.standard.string(forKey: "pc").flatMap { MemoryPC.sample($0, isMissing: !server.missingTables.isEmpty) }
        return MemoryBackend(server: server, isSignedIn: mode != nil || desk != nil, failure: mode == "offline" ? .offline : nil, reportsEvents: true, pc: desk)
    }

    /// `-todos one|few|many` starts with to-dos and routines around today.
    private static var todoSample: TodoBook? {
        guard let kind = UserDefaults.standard.string(forKey: "todos") else { return nil }
        let now = clock(), today = CalendarDay(now)
        var book = TodoBook()
        func todo(_ title: String, _ offset: Int = 0, _ time: ClockTime? = nil, done: Bool = false) {
            let id = UUID()
            book.todos[id] = Todo(id: id, title: title, day: today.adding(days: offset), time: time, completion: done ? .init(day: today, at: now) : nil, createdAt: now, changedAt: now)
        }
        func routine(_ name: String, _ rule: RepeatRule, _ basis: Routine.Basis, _ offset: Int = 0, _ time: ClockTime? = nil) {
            let id = UUID()
            let schedule = Routine.Schedule(rule: rule, basis: basis, start: today.adding(days: offset))
            book.routines[id] = Routine(id: id, name: name, schedule: schedule, time: time, createdAt: now.addingTimeInterval(Double(book.routines.count)), changedAt: now)
        }
        routine("Handtuch wechseln", RepeatRule(unit: .day, count: 4), .completion)
        guard kind != "one" else { return book }
        routine("Staubsaugen", .weekly, .fixed, 2)
        routine("Klinge wechseln", .biweekly, .completion, 5, ClockTime(hour: 9, minute: 0))
        todo("Wäsche aufhängen", 0, ClockTime(hour: 23, minute: 58))
        todo("Geschirrspüler ausräumen")
        todo("Paket abholen", done: true)
        todo("Friseur anrufen", 2, ClockTime(hour: 10, minute: 0))
        guard kind == "many" else { return book }
        todo("Bücher zurückgeben", -3)
        for title in ["Rechnung für die neue Waschmaschine heraussuchen und an die Versicherung schicken", "Pflanzen gießen", "Fahrrad aufpumpen", "Müll rausbringen", "Oma anrufen", "Einkaufen", "Fenster putzen", "Post öffnen"] { todo(title) }
        return book
    }

    private static func testFolder(_ name: String) -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: name)
        if UserDefaults.standard.bool(forKey: "resetPlans") {
            try? FileManager.default.removeItem(at: folder)
        }
        return folder
    }

    /// Nine blocks, more than fit on the screen.
    static let fullTemplate: DayTemplate = {
        let work = SampleCatalog.productiveActivities, sport = SampleCatalog.sportActivities
        let anchors = Anchor.newDayDefaults().map(PlanItem.anchor)
        let first = [0, 0, 1].map { PlanItem.block(ActivityBlock(kind: .productive, activity: work[$0], workspace: SampleCatalog.workspaces[$0])) }
        let second = [1, 2, 3].map { PlanItem.block(ActivityBlock(kind: .productive, activity: work[$0], durationMinutes: 45)) }
        let last = [0, 3].map { PlanItem.block(ActivityBlock(kind: .sport, activity: sport[$0])) } + [.block(ActivityBlock(kind: .productive))]
        return DayTemplate(id: "full", name: "Voller Tag", items: [anchors[0]] + first + [anchors[1]] + second + [anchors[2]] + last)
    }()

    private static func longPlan(_ day: CalendarDay) -> DayPlan {
        var items = fullTemplate.items
        let long = Activity(id: "long", name: "Vorbereitung der Abschlusspräsentation", symbol: "doc.text")
        items[1] = .block(ActivityBlock(kind: .productive, activity: long, workspace: SampleCatalog.workspaces[0], durationMinutes: 90))
        items.insert(.block(ActivityBlock(kind: .sport)), at: 2)
        items.append(.anchor(Anchor(name: "Gemeinsamer Ausklang mit der ganzen Familie")))
        return DayPlan(day: day, items: items)
    }

    /// `-now 2026-12-31T23:59:30` starts the app's clock at that local time.
    private static var clock: () -> Date {
        let style = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().time(includingFractionalSeconds: false)
        guard let text = UserDefaults.standard.string(forKey: "now"), let start = try? style.parse(text) else {
            return { .now }
        }
        let offset = start.timeIntervalSinceNow
        return { Date(timeIntervalSinceNow: offset) }
    }

    private static func sampleMonth(around today: CalendarDay) -> [DayEntry] {
        let work = SampleCatalog.productiveActivities
        let sport = SampleCatalog.sportActivities
        let long = Activity(id: "long", name: "Vorbereitung der Abschlusspräsentation", symbol: "doc.text")

        func entry(_ offset: Int, _ status: PlanStatus, _ blocks: [(BlockKind, Activity?, Int)]) -> DayEntry {
            let anchors = Anchor.newDayDefaults().map(PlanItem.anchor)
            let items = blocks.flatMap { kind, activity, count in
                (0..<count).map { _ in PlanItem.block(ActivityBlock(kind: kind, activity: activity)) }
            }
            return DayEntry(status: status, plan: DayPlan(
                day: today.adding(days: offset),
                items: [anchors[0]] + items + anchors.dropFirst()
            ))
        }

        return [
            entry(-9, .planned, [(.productive, work[1], 2), (.sport, sport[3], 1)]),
            entry(-2, .draft, [(.productive, work[2], 1)]),
            entry(0, .planned, [(.productive, work[0], 2), (.sport, sport[0], 1)]),
            // 8 blocks: the only sport comes last.
            entry(1, .draft, [(.productive, work[0], 3), (.productive, work[1], 2), (.productive, work[2], 2), (.sport, sport[1], 1)]),
            entry(3, .planned, []),
            // 12 blocks, one long name.
            entry(6, .planned, [(.productive, long, 5), (.productive, nil, 3), (.sport, nil, 2), (.productive, work[3], 2)]),
            // 20 blocks.
            entry(8, .draft, [
                (.productive, work[0], 7), (.productive, work[1], 5), (.productive, work[2], 4),
                (.productive, work[3], 2), (.sport, sport[2], 1), (.sport, sport[0], 1),
            ]),
        ]
    }
}
#endif

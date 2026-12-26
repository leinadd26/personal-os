import SwiftUI

/// Start states for UI tests and screenshots, e.g. `-scenario overview`.
/// Release builds always start with what is stored on the device.
enum LaunchScenario: String {
    case empty
    case filled
    case overview
    /// Days with very different contents, for the calendar.
    case month
    /// A finished plan with many blocks, long names and missing values, for the iPhone.
    case long
    /// Saves for real, but apart from the device's own plans. `-resetPlans YES` starts from scratch.
    case stored

    @MainActor
    static func makePlanner() -> PlannerStore {
        #if DEBUG
        if let scenario = UserDefaults.standard.string(forKey: "scenario").flatMap({ LaunchScenario(rawValue: $0) }) {
            return scenario.planner
        }
        #endif
        return PlannerStore(archive: AppStorages.device.plans)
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

    /// `-computerStatus online|offline` simulates a connection in debug builds.
    static var computerStatus: ComputerStatus {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "computerStatus").flatMap { ComputerStatus(rawValue: $0) } ?? .unknown
        #else
        return .unknown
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
        case .month:
            return PlannerStore(samples: Self.sampleMonth(around: today), now: clock)
        case .long:
            return PlannerStore(samples: [DayEntry(status: .planned, plan: Self.longPlan(today))], now: clock)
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

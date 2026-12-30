import SwiftUI

/// Everything the app works with, wired together once. Also reached from outside the windows, for
/// steps that are taken on the lock screen.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let isPhone: Bool
    let setup: Setup
    let planner: PlannerStore
    let library: LibraryStore
    let todos: TodoStore
    let desk = TodoDesk()
    /// Only the iPhone reminds.
    let reminders: Reminders?
    /// Only the iPhone carries out a day.
    let runs: RunStore?
    let sync: SyncStore
    let pcs: PCStore
    private let activity = DayActivityPresenter()
    /// The to-dos on the lock screen.
    private let glancer = TodoGlancer()
    /// Unknown until the stored session was looked for.
    private var isSignedIn: Bool?
    /// A step from the lock screen updates the display itself.
    private var isTakingStep = false

    init() {
        isPhone = UIDevice.current.userInterfaceIdiom == .phone
        // Before the stores, which may create files of their own.
        setup = LaunchScenario.makeSetup()
        planner = LaunchScenario.makePlanner()
        library = LaunchScenario.makeLibrary()
        runs = isPhone ? LaunchScenario.makeRuns(planner: planner) : nil
        todos = LaunchScenario.makeTodos()
        reminders = isPhone ? Reminders(center: LaunchScenario.makeReminderCenter()) : nil
        let backend = LaunchScenario.makeBackend(isPhone: isPhone)
        pcs = LaunchScenario.makePCs(backend: backend)
        sync = LaunchScenario.makeSync(backend: backend, planner: planner, library: library, runs: runs, todos: todos)

        planner.onChange = { [sync] in sync.noteChange() }
        library.onChange = { [sync] in sync.noteChange() }
        sync.onOpen = { [weak self, todos, pcs] in
            pcs.open($0)
            self?.isSignedIn = true
            todos.use(account: $0)
            self?.updateGlance()
        }
        sync.onClose = { [weak self, pcs] in
            pcs.close()
            self?.isSignedIn = false
            self?.updateGlance()
        }
        todos.onChange = { [weak self] in
            guard let self else { return }
            sync.noteChange()
            reminders?.update(todos)
            updateGlance()
        }
        reminders?.onOpen = { [desk] in desk.showList() }
        NewTodoIntent.connect { [desk, todos] in
            todos.refresh()
            desk.capture(on: todos.today)
        }
        reminders?.update(todos)
        updateGlance()
        guard let runs else { return }
        runs.onChange = { [weak self] in
            guard let self, !isTakingStep else { return }
            showActivity(isStep: true)
            sync.noteChange()
        }
        TakeStepIntent.handler = { [weak self] step, token, tapped in await self?.take(step, token, tapped) }
        // Whatever is left over from earlier follows the run again.
        showActivity()
    }

    // MARK: Lock screen and Dynamic Island

    /// To-dos of an account leave the lock screen together with it. Those from before the first sign-in
    /// belong to the device.
    private func updateGlance() {
        if todos.book.accountID == nil || isSignedIn == true {
            glancer.update(todos.glance)
        } else if isSignedIn == false {
            glancer.update(TodoGlance(isSignedOut: true))
        }
    }

    private func showActivity(isStep: Bool = false) {
        guard let runs else { return }
        // Only starting a block creates one. Whoever removes it doesn't get it back by opening the app.
        let mayStart = isStep && runs.run?.hasJustStarted == true
        Task { await activity.show(runs.run, library: library, mayStart: mayStart) }
    }

    /// A step from the lock screen, through the same store as in the app.
    private func take(_ step: DayActivityStep, _ token: String, _ tapped: Date) async {
        guard let runs, let step = DayRun.Step(rawValue: step.rawValue) else { return }
        // Saved on the device first, then shown. Everything else waits until after that.
        isTakingStep = true
        let isTaken = runs.perform(step, for: token, tapped: tapped)
        isTakingStep = false
        // Also after a refused tap, so that an outdated display is corrected.
        await activity.show(runs.run, library: library, wasRefused: !isTaken)
        // The system waits for this to return before it accepts the step as done.
        Task {
            sync.noteChange()
            enterBackground()
        }
    }

    /// On every return to the app.
    func becomeActive() async {
        #if DEBUG
        if let sample = DayActivityAttributes.ContentState.requestedSample {
            return await activity.show(sample, runID: UUID(), mayStart: true)
        }
        #endif
        showActivity()
        await reminders?.checkPermission()
        reminders?.update(todos)
        await sync.resume()
    }

    /// Gives what was changed last the chance to leave before the system suspends the app.
    func enterBackground() {
        guard sync.pendingCount > 0 else { return }
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask {
            app.endBackgroundTask(id)
            id = .invalid
        }
        Task {
            await sync.synchronize()
            if id != .invalid { app.endBackgroundTask(id) }
            id = .invalid
        }
    }
}

extension SyncStore {
    /// Who writes what: the iPad plans and keeps the library, the iPhone carries out. So the two
    /// never write the same row, and a conflict stays the exception.
    /// To-dos and routines are the exception: both devices write them, and their changes are put together.
    static func appLanes(planner: PlannerStore, library: LibraryStore, runs: RunStore?, todos: TodoStore) -> Lanes {
        let isPlanner = runs == nil
        return { folder in
            // Names before the plans that use them.
            let lanes: [any SyncLaneProtocol] = [
                SyncLane<ActivityValue>(.activities, folder: folder, isAuthor: { _ in isPlanner }, isSample: \.entry.isUntouchedSample) {
                    library.library.activities.values { ActivityValue(position: $0, entry: $1) }
                } onReceive: { library.adopt($1.entry) },

                SyncLane<WorkspaceValue>(.workspaces, folder: folder, isAuthor: { _ in isPlanner }, isSample: \.isUntouchedSample) {
                    library.library.workspaces.values { WorkspaceValue(position: $0, workspace: $1.workspace, isArchived: $1.isArchived) }
                } onReceive: { library.adopt($1.workspace, isArchived: $1.isArchived) },

                SyncLane<TemplateValue>(.templates, folder: folder, isAuthor: { _ in isPlanner }, isSample: \.template.isUntouchedSample) {
                    library.library.templates.values { TemplateValue(position: $0, template: $1) }
                } onReceive: { library.adopt($1.template) },

                SyncLane<PlanValue>(.plans, folder: folder, isAuthor: { _ in isPlanner }) {
                    planner.entries.compactMapValues(\.confirmedPlan).byID { PlanValue(plan: $0) }
                } onReceive: { _, value in
                    withAnimation(.planEdit) {
                        planner.adopt(value.plan)
                        runs?.refresh()
                    }
                },

                SyncLane<RunValue>(.runs, folder: folder, isAuthor: { _ in !isPlanner }) {
                    (runs?.history ?? planner.runs).byID { RunValue(run: $0) }
                } onReceive: { _, value in
                    try withAnimation(.planEdit) {
                        if let runs { try runs.adopt(value.run) } else { try planner.adopt(value.run) }
                    }
                },

                SyncLane<RoutineValue>(.routines, folder: folder, isAuthor: { _ in true }) {
                    todos.book.routines.byKey { RoutineValue(routine: $0) }
                } onReceive: { _, value in withAnimation(.planEdit) { todos.adopt(value.routine) } },

                SyncLane<CompletionValue>(.routineCompletions, folder: folder, isAuthor: { _ in true }) {
                    todos.book.completions.mapValues { CompletionValue(completion: $0) }
                } onReceive: { _, value in withAnimation(.planEdit) { todos.adopt(value.completion) } },

                SyncLane<TodoValue>(.todos, folder: folder, isAuthor: { _ in true }) {
                    todos.book.todos.byKey { TodoValue(todo: $0) }
                } onReceive: { _, value in withAnimation(.planEdit) { todos.adopt(value.todo) } },
            ]
            return lanes
        }
    }
}

private extension Array where Element: Identifiable, Element.ID == String {
    func values<Value>(_ make: (Int, Element) -> Value) -> [String: Value] {
        Dictionary(enumerated().map { ($0.element.id, make($0.offset, $0.element)) }, uniquingKeysWith: { first, _ in first })
    }
}

private extension Dictionary where Key == UUID {
    func byKey<Result>(_ make: (Value) -> Result) -> [String: Result] {
        Dictionary<String, Result>(uniqueKeysWithValues: map { ($0.key.uuidString.lowercased(), make($0.value)) })
    }
}

private extension Dictionary where Key == CalendarDay {
    func byID<Result>(_ make: (Value) -> Result) -> [String: Result] {
        Dictionary<String, Result>(uniqueKeysWithValues: map { ($0.key.id, make($0.value)) })
    }
}

import SwiftUI

@main
struct PersonalOSApp: App {
    @State private var planner: PlannerStore
    @State private var library: LibraryStore
    @State private var runs: RunStore

    init() {
        let planner = LaunchScenario.makePlanner()
        _planner = State(initialValue: planner)
        _library = State(initialValue: LaunchScenario.makeLibrary())
        _runs = State(initialValue: LaunchScenario.makeRuns(planner: planner))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                // The device decides, not the width: a narrow iPad window keeps the planner.
                if UIDevice.current.userInterfaceIdiom == .phone {
                    RunView(runs: runs, library: library)
                } else {
                    RootView(planner: planner, library: library)
                }
            }
            .preferredColorScheme(LaunchScenario.forcedColorScheme)
        }
    }
}

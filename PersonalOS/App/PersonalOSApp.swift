import SwiftUI

@main
struct PersonalOSApp: App {
    private let model = AppModel.shared

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                // The device decides, not the width: a narrow iPad window keeps the planner.
                if let runs = model.runs {
                    RunView(runs: runs, library: model.library)
                } else {
                    RootView(planner: model.planner, library: model.library)
                }
            }
            .environment(model.sync)
            .preferredColorScheme(LaunchScenario.forcedColorScheme)
        }
        // Also runs at launch.
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: Task { await model.becomeActive() }
            case .background: model.enterBackground()
            default: break
            }
        }
    }
}

import SwiftUI

@main
struct PersonalOSApp: App {
    @State private var planner = LaunchScenario.makePlanner()

    var body: some Scene {
        WindowGroup {
            RootView(planner: planner)
                .preferredColorScheme(LaunchScenario.forcedColorScheme)
        }
    }
}

import SwiftUI

@main
struct PersonalOSApp: App {
    @State private var planner = LaunchScenario.makePlanner()
    @State private var library = LaunchScenario.makeLibrary()

    var body: some Scene {
        WindowGroup {
            RootView(planner: planner, library: library)
                .preferredColorScheme(LaunchScenario.forcedColorScheme)
        }
    }
}

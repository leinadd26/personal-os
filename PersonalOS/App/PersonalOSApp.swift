import SwiftUI

@main
struct PersonalOSApp: App {
    @State private var store = LaunchScenario.makeStore()

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                .preferredColorScheme(LaunchScenario.forcedColorScheme)
        }
    }
}

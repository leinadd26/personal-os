import SwiftUI

#Preview("Leerer Tag", traits: .landscapeLeft) {
    RootView(store: LaunchScenario.empty.store)
}

#Preview("Planning", traits: .landscapeLeft) {
    RootView(store: LaunchScenario.filled.store)
}

#Preview("Planning – Dark", traits: .landscapeLeft) {
    RootView(store: LaunchScenario.filled.store)
        .preferredColorScheme(.dark)
}

#Preview("Overview", traits: .landscapeLeft) {
    RootView(store: LaunchScenario.overview.store)
}

#Preview("Overview – Dark", traits: .landscapeLeft) {
    RootView(store: LaunchScenario.overview.store)
        .preferredColorScheme(.dark)
}

#Preview("Planning – Hochformat") {
    RootView(store: LaunchScenario.filled.store)
}

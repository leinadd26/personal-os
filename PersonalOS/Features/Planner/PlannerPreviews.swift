import SwiftUI

#if DEBUG
#Preview("Leerer Tag", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.empty.planner)
}

#Preview("Planning", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.filled.planner)
}

#Preview("Planning – Dark", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.filled.planner)
        .preferredColorScheme(.dark)
}

#Preview("Overview", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.overview.planner)
}

#Preview("Overview – Dark", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.overview.planner)
        .preferredColorScheme(.dark)
}

#Preview("Planning – Hochformat") {
    RootView(planner: LaunchScenario.filled.planner)
}

#Preview("Kalender", traits: .landscapeLeft) {
    let planner = LaunchScenario.month.planner
    planner.go(to: .calendar)
    return RootView(planner: planner)
}
#endif

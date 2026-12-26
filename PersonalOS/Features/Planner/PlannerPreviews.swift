import SwiftUI

#if DEBUG
#Preview("Leerer Tag", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.empty.planner, library: LibraryStore())
}

#Preview("Planning", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.filled.planner, library: LibraryStore())
}

#Preview("Planning – Dark", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.filled.planner, library: LibraryStore())
        .preferredColorScheme(.dark)
}

#Preview("Overview", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.overview.planner, library: LibraryStore())
}

#Preview("Overview – Dark", traits: .landscapeLeft) {
    RootView(planner: LaunchScenario.overview.planner, library: LibraryStore())
        .preferredColorScheme(.dark)
}

#Preview("Planning – Hochformat") {
    RootView(planner: LaunchScenario.filled.planner, library: LibraryStore())
}

#Preview("Kalender", traits: .landscapeLeft) {
    let planner = LaunchScenario.month.planner
    planner.go(to: .calendar)
    return RootView(planner: planner, library: LibraryStore())
}
#endif

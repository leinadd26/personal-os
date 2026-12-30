import SwiftUI

@main
struct PersonalOSApp: App {
    private let model = AppModel.shared

    @Environment(\.scenePhase) private var scenePhase
    /// Another number is another start of the preview.
    @State private var replay = 0

    private var setup: Setup { model.setup }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if setup.stage == .done {
                    app
                        .accessibilityHidden(setup.isPreviewing)
                        .transition(.identity)
                }
                if setup.stage != .done || setup.isPreviewing { onboarding }
            }
            .environment(model.sync)
            .environment(model.pcs)
            .environment(setup)
            .preferredColorScheme(setup.stage != .done || setup.isPreviewing ? .dark : LaunchScenario.forcedColorScheme)
            .task { await setup.decide { await model.sync.restore() } }
        }
        // Also runs at launch.
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                LaunchScenario.pressControl()
                Task { await model.becomeActive() }
            case .background: model.enterBackground()
            default: break
            }
        }
    }

    @ViewBuilder
    private var app: some View {
        // The device decides, not the width: a narrow iPad window keeps the planner.
        if let runs = model.runs {
            RunView(runs: runs, library: model.library, todos: model.todos, desk: model.desk, reminders: model.reminders)
        } else {
            RootView(planner: model.planner, library: model.library, todos: model.todos, desk: model.desk)
        }
    }

    @ViewBuilder
    private var onboarding: some View {
        ZStack {
            Color(red: 0.0235, green: 0.022, blue: 0.039).ignoresSafeArea()
            if setup.isPreviewing {
                // An account of its own: the real one, the plans and the run are out of reach.
                OnboardingView(account: PreviewAccount(deviceKind: model.isPhone ? .iPhone : .iPad), isPreview: true) {
                    replay += 1
                } onFinish: {
                    withAnimation(.easeInOut(duration: 0.4)) { setup.isPreviewing = false }
                }
                .id(replay)
            } else if setup.stage != .checking {
                OnboardingView(account: model.sync) {
                    withAnimation(.easeInOut(duration: 0.4)) { setup.finish() }
                }
            }
        }
        .zIndex(1)
        .transition(.opacity)
    }
}

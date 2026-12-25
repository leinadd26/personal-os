import SwiftUI

/// Start states for UI tests and screenshots, e.g. `-scenario overview`.
/// Release builds always start with a new day.
enum LaunchScenario: String {
    case empty
    case filled
    case overview

    @MainActor
    static func makeStore() -> TodayStore {
        #if DEBUG
        let scenario = UserDefaults.standard.string(forKey: "scenario").flatMap { LaunchScenario(rawValue: $0) }
        return (scenario ?? .empty).store
        #else
        return TodayStore()
        #endif
    }

    /// `-appearance light|dark` forces an appearance in debug builds; otherwise the system decides.
    static var forcedColorScheme: ColorScheme? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "appearance") {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
        #else
        return nil
        #endif
    }

    @MainActor
    var store: TodayStore {
        switch self {
        case .empty: TodayStore()
        case .filled: TodayStore(plan: .sample())
        case .overview: TodayStore(plan: .sample(), mode: .overview)
        }
    }
}

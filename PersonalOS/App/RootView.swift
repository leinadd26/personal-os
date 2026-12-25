import SwiftUI

/// The app frame. iPadOS renders the tabs as a floating Liquid Glass pill at the top,
/// iOS as a tab bar at the bottom. Further pages become further tabs.
struct RootView: View {
    let store: TodayStore

    var body: some View {
        TabView {
            Tab("Heute", systemImage: "sun.max") {
                TodayView(store: store)
            }
        }
        // The interface is German for now, whatever the device language.
        .environment(\.locale, Locale(identifier: "de_DE"))
    }
}

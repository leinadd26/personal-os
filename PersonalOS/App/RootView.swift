import SwiftUI

/// The app frame. iPadOS renders the tabs as a floating Liquid Glass pill at the top,
/// iOS as a tab bar at the bottom. Further pages become further tabs.
struct RootView: View {
    let planner: PlannerStore
    let library: LibraryStore

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            Tab("Planer", systemImage: "calendar.day.timeline.left") {
                PlannerView(planner: planner)
            }
            Tab("Bibliothek", systemImage: "books.vertical") {
                LibraryView(library: library)
            }
        }
        .environment(library)
        // The interface is German for now, whatever the device language.
        .environment(\.locale, Locale(identifier: "de_DE"))
        // Here and not in the planner, so that the date also moves on while the library is open.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refresh()
            } else {
                planner.commitOpenInput()
                library.commitOpenInput()
            }
            planner.retrySaving()
            library.retrySaving()
        }
        // Also covers a changed clock or time zone.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(planner.timeUntilMidnight + 0.2))
                if !Task.isCancelled { refresh() }
            }
        }
    }

    private func refresh() {
        afterTyping(planner.isTyping) {
            withAnimation(.pageChange) { planner.refreshToday() }
        }
    }
}

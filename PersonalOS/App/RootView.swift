import SwiftUI

/// The app frame. iPadOS renders the tabs as a floating Liquid Glass pill at the top,
/// iOS as a tab bar at the bottom. Further pages become further tabs.
struct RootView: View {
    let planner: PlannerStore
    let library: LibraryStore
    var todos = TodoStore()
    var desk = TodoDesk()

    private enum Page { case planner, library }
    @State private var page = Page.planner

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $page) {
            Tab("Planer", systemImage: "calendar.day.timeline.left", value: Page.planner) {
                PlannerView(planner: planner, todos: todos, desk: desk)
            }
            Tab("Bibliothek", systemImage: "books.vertical", value: Page.library) {
                LibraryView(library: library, todos: todos)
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
            todos.retrySaving()
        }
        // Also covers a changed clock or time zone.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        // The control also exists on the iPad.
        .onChange(of: desk.captureRequests, initial: true) { _, count in
            if count > 0 { showTodos() }
        }
        // So does the widget.
        .onOpenURL { url in
            if url == TodoLink.list { showTodos() }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(planner.timeUntilMidnight + 0.2))
                if !Task.isCancelled { refresh() }
            }
        }
    }

    private func showTodos() {
        afterTyping(planner.isTyping || library.isTyping || todos.isTyping) {
            page = .planner
            planner.go(to: .today)
            desk.showList()
        }
    }

    private func refresh() {
        afterTyping(planner.isTyping) {
            withAnimation(.pageChange) {
                planner.refreshToday()
                todos.refresh()
            }
        }
    }
}

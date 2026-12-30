import SwiftUI

/// The iPhone's one page: the day while it is carried out. Upright it shows the timeline, on its side
/// the full screen runner. Turning the device only changes the view, never the run.
struct RunView: View {
    let runs: RunStore
    let library: LibraryStore
    var todos = TodoStore()
    var desk = TodoDesk()
    var reminders: Reminders?

    @Environment(\.scenePhase) private var scenePhase
    /// Here and not at the button, so that turning the phone doesn't close the settings.
    @State private var showsSettings = false
    @State private var card = PCCardState()
    @Environment(PCStore.self) private var pcs: PCStore?

    var body: some View {
        GeometryReader { area in
            Group {
                if let run = runs.run {
                    if area.size.width > area.size.height {
                        RunnerView(runs: runs, run: run)
                    } else {
                        RunDayView(runs: runs, run: run, todos: todos, desk: desk) { showsSettings = true }
                    }
                } else {
                    EmptyRunView(todos: todos, desk: desk, onSettings: { showsSettings = true }) { withAnimation(.planEdit) { runs.startExample() } }
                }
            }
            .frame(width: area.size.width, height: area.size.height)
        }
        .modifier(PCCardHost(card: card, library: library, isCovered: isCovered))
        // Below the card's blur, so that the edges of the screen stay as they are.
        .background { Color.pageBackground.ignoresSafeArea() }
        // So that a block knows whether its workspace is running.
        .task(id: PCStore.Listening(isActive: scenePhase == .active, isSignedIn: pcs?.isSignedIn == true)) {
            if scenePhase == .active { await pcs?.follow() }
        }
        .sheet(isPresented: $showsSettings) { SettingsView(runs: runs) }
        .sheet(isPresented: Binding(get: { desk.isListOpen && !showsSettings }, set: { if !$0 { desk.closeList() } })) {
            TodoSheet(desk: desk, todos: todos, reminders: reminders)
        }
        // From outside. Over the list, the list shows it itself.
        .sheet(isPresented: Binding(get: { desk.draft != nil && !desk.isListOpen && !showsSettings }, set: { if !$0 { desk.draft = nil } })) {
            TodoFormSheet(desk: desk, todos: todos, reminders: reminders)
        }
        .onChange(of: desk.captureRequests) {
            showsSettings = false
            card.close()
        }
        .modifier(GlintReasons(runs: runs, todos: todos, desk: desk, isCovered: isCovered || card.isShown))
        .environment(library)
        .environment(\.locale, Locale(identifier: "de_DE"))
        .sensoryFeedback(.impact(weight: .medium), trigger: runs.run?.phase) { old, new in
            old != nil && new != nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
            todos.retrySaving()
            runs.retrySaving()
            library.retrySaving()
        }
        // A tap on the lock screen or the Dynamic Island.
        .onOpenURL { url in
            showsSettings = false
            card.close()
            // The widget. What is being written stays, above the list.
            if url == TodoLink.list { return desk.showList() }
            desk.closeList()
            runs.showCurrentEntry()
        }
        // Also covers a changed clock or time zone.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(runs.timeUntilMidnight + 0.2))
                if !Task.isCancelled { refresh() }
            }
        }
    }

    private func refresh() {
        withAnimation(.pageChange) {
            runs.refresh()
            todos.refresh()
        }
    }

    private var isCovered: Bool { showsSettings || desk.isListOpen || desk.draft != nil }
}

/// Notices when the light may run across the pill.
private struct GlintReasons: ViewModifier {
    let runs: RunStore
    let todos: TodoStore
    let desk: TodoDesk
    let isCovered: Bool

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// Returning from a glance at the notification centre is no new start.
    @State private var wasAway = true
    /// Everything that was open since the start. What comes back after a mistake is nothing new.
    @State private var known: Set<String> = []

    private var openIDs: Set<String> {
        let day = todos.day(todos.today)
        return Set(day.open.map(\.id))
    }

    private var isPausing: Bool { if case .pause = runs.run?.phase { true } else { false } }

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .background { wasAway = true }
                guard phase == .active, wasAway else { return }
                wasAway = false
                glint(after: 0.6)
            }
            .onChange(of: openIDs, initial: true) { _, ids in
                if !ids.isSubset(of: known) { glint(after: 0.35) }
                known.formUnion(ids)
            }
            .onChange(of: isPausing) { _, isPausing in if isPausing { glint(after: 0.7) } }
            .onChange(of: isCovered) { _, isCovered in
                guard !isCovered else { return }
                wait(0.45) { desk.uncover(count: openIDs.count, isFocusing: runs.run?.isActive == true) }
            }
    }

    /// Once the page itself has come to rest.
    private func glint(after seconds: Double) {
        wait(seconds) {
            desk.glint(count: openIDs.count, isFocusing: runs.run?.isActive == true, isCovered: isCovered || verticalSizeClass == .compact)
        }
    }

    private func wait(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            action()
        }
    }
}

/// The two quiet ways out of the day, always in the same corner.
struct RunCorner: View {
    let todos: TodoStore
    let desk: TodoDesk
    var isWaiting = false
    let onSettings: () -> Void

    @Environment(\.openPCCard) private var openPCCard

    var body: some View {
        HStack(spacing: 4) {
            TodoPill(count: todos.day(todos.today).openCount, glints: desk.glints) { desk.showList() }
            SettingsGear(isWaiting: isWaiting, action: onSettings)
                // For everyone who can't swipe in from the edge.
                .accessibilityAction(named: "Workspaces auf dem PC") { openPCCard?(nil) }
        }
    }
}

/// No finished plan for today.
private struct EmptyRunView: View {
    let todos: TodoStore
    let desk: TodoDesk
    let onSettings: () -> Void
    let onTryExample: () -> Void

    @Environment(SyncStore.self) private var sync: SyncStore?

    var body: some View {
        ContentUnavailableView {
            Label("Heute ist nichts geplant", systemImage: "calendar")
        } description: {
            Text(sync?.account == nil
                ? "Hier läuft dein fertig geplanter Tag. Melde dich in den Einstellungen an, damit er vom iPad kommt."
                : "Sobald du den Tag auf dem iPad fertig planst, erscheint er hier.")
        } actions: {
            Button("Beispieltag ausprobieren", action: onTryExample)
                .buttonStyle(RunButtonStyle(tint: .indigo))
                .fixedSize()
                .accessibilityIdentifier("try-example")
        }
        .overlay(alignment: .topTrailing) {
            RunCorner(todos: todos, desk: desk, onSettings: onSettings).padding(.horizontal, 20).padding(.top, 8)
        }
    }
}

/// The large action of both orientations. Without a tint it stays neutral.
struct RunButtonStyle: ButtonStyle {
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            // White would be hard to read on the system's green.
            .foregroundStyle(tint == nil ? Color.primary : tint == .green ? .black : .white)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(tint ?? Color(uiColor: .tertiarySystemFill), in: .capsule)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Takes the next step. At the end of the example it offers to start over, at the end of an earlier
/// day it leads to today.
struct RunActionButton: View {
    let runs: RunStore
    let run: DayRun

    var body: some View {
        if let step = run.nextStep {
            Button {
                withAnimation(.planEdit) { _ = runs.perform(step) }
            } label: {
                let title = step.title(for: run.currentBlock)
                ZStack {
                    Label(title, systemImage: step.symbol(for: run.currentBlock))
                        .id(title)
                        .transition(.takingTurns)
                }
                // The new title moves along with the button.
                .geometryGroup()
            }
            .accessibilityLabel(step.title(for: run.currentBlock))
            .buttonStyle(RunButtonStyle(tint: step.isProminent(for: run.currentBlock) ? run.tint : nil))
            .accessibilityIdentifier("run-action")
        } else if run.isExample {
            Button("Beispieltag wiederholen") {
                withAnimation(.planEdit) { runs.startExample() }
            }
            .buttonStyle(RunButtonStyle())
            .accessibilityIdentifier("run-repeat")
        } else if runs.canMoveToToday {
            MoveToTodayButton(runs: runs)
                .buttonStyle(RunButtonStyle())
        }
    }
}

/// Goes on with a stopped stopwatch.
struct RunResumeButton: View {
    let runs: RunStore

    var body: some View {
        Button("Fortsetzen") {
            withAnimation(.planEdit) { _ = runs.perform(.resume) }
        }
        .font(.headline)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 24)
        .frame(minHeight: 48)
        .contentShape(.capsule)
        .buttonStyle(.plain)
        .accessibilityIdentifier("run-resume")
    }
}

struct MoveToTodayButton: View {
    let runs: RunStore

    var body: some View {
        Button("Zum heutigen Tag") {
            withAnimation(.pageChange) { runs.moveToToday() }
        }
        .accessibilityIdentifier("move-to-today")
    }
}

/// Marks the example and lets it start over or end.
struct ExampleMenu: View {
    let runs: RunStore

    var body: some View {
        Menu {
            Button("Beispieltag zurücksetzen", systemImage: "arrow.counterclockwise") {
                withAnimation(.planEdit) { runs.startExample() }
            }
            Button(runs.hasRealDay ? "Zurück zu meinem Tag" : "Beispieltag schließen", systemImage: runs.hasRealDay ? "arrow.uturn.backward" : "xmark") {
                withAnimation(.pageChange) { runs.closeExample() }
            }
        } label: {
            HStack(spacing: 6) {
                Text("Beispieltag")
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color(uiColor: .tertiarySystemFill), in: .capsule)
            // At least 44 points to touch.
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("example-menu")
    }
}

struct RunProgress: View {
    let value: Double
    let tint: Color

    var body: some View {
        Capsule()
            .fill(Color(uiColor: .tertiarySystemFill))
            .overlay {
                GeometryReader { area in
                    Capsule()
                        .fill(tint)
                        .frame(width: value > 0 ? max(area.size.height, area.size.width * value) : 0)
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
    }
}

import SwiftUI

/// Today's to-dos on the iPhone.
struct TodoSheet: View {
    let desk: TodoDesk
    let todos: TodoStore
    let reminders: Reminders?

    @State private var showsDone = false
    /// The rows and the bar below them, each by itself. Neither depends on how high the sheet is, so
    /// that the height can never chase itself.
    @State private var rowsHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 0
    /// Until the form is completely gone. The list keeps still below it.
    @State private var isFormShown = false
    @State private var height: CGFloat
    @State private var detent: PresentationDetent
    @Environment(\.openURL) private var openURL

    /// Longer lists scroll or are pulled up.
    private static let tallest: CGFloat = 460

    init(desk: TodoDesk, todos: TodoStore, reminders: Reminders?) {
        self.desk = desk
        self.todos = todos
        self.reminders = reminders
        // Close to the real height, so that the sheet doesn't jump once it is measured.
        let day = todos.day(todos.today)
        let rows = max(1, day.open.count) + day.overdue.count + (day.done.isEmpty ? 0 : 1)
        let height = min(CGFloat(rows) * 52 + 170, Self.tallest)
        _height = State(initialValue: height)
        _detent = State(initialValue: .height(height))
    }

    private var day: TodoStore.Day { todos.day(todos.today) }

    var body: some View {
        let day = day
        NavigationStack {
            List {
                if needsPermission(day) { permission }
                if day.open.isEmpty, day.overdue.isEmpty {
                    Label(day.done.isEmpty ? "Heute steht nichts an" : "Alles erledigt", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("todos-empty")
                }
                if !day.open.isEmpty {
                    Section { ForEach(day.open) { row($0) } }
                }
                if !day.overdue.isEmpty {
                    Section("Noch offen") { ForEach(day.overdue) { row($0, showsDay: true) } }
                }
                if !day.done.isEmpty {
                    Section {
                        DoneHeader(count: day.done.count, isExpanded: $showsDone)
                        if showsDone { ForEach(day.done) { row($0, showsDay: $0.day != todos.today) } }
                    }
                }
            }
            .listSectionSpacing(16)
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.height.rounded(.up)
            } action: { _, height in
                rowsHeight = height
            }
            .navigationTitle("To-dos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // A cross: the check belongs to the to-dos.
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Schließen", systemImage: "xmark") { desk.closeList() }
                        .accessibilityIdentifier("todos-close")
                }
            }
            .safeAreaInset(edge: .bottom) { bottom.onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { barHeight = $0 } }
        }
        .presentationDetents([.height(height), .large], selection: $detent)
        // Quiet behind text and controls, whatever colour the page below has.
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
        .environment(\.locale, Locale(identifier: "de_DE"))
        .onChange(of: [rowsHeight, barHeight]) { fit() }
        .onChange(of: desk.draft == nil, initial: true) { _, isGone in if !isGone { isFormShown = true } }
        .sheet(isPresented: Binding(get: { desk.draft != nil }, set: { if !$0 { desk.draft = nil } }), onDismiss: {
            isFormShown = false
            fit()
        }) {
            TodoFormSheet(desk: desk, todos: todos, reminders: reminders)
        }
        .onDisappear { todos.dismissUndo() }
        .sensoryFeedback(.impact(weight: .light), trigger: day.done.count)
    }

    /// Follows the content. Once pulled up, the sheet stays there.
    private func fit() {
        guard !isFormShown, rowsHeight > 0, barHeight > 0 else { return }
        // With the title bar and the margin above the rows.
        let next = min(max(rowsHeight + barHeight + 72, 200), Self.tallest)
        guard abs(next - height) > 1 else { return }
        let isPulledUp = detent == .large
        height = next
        if !isPulledUp { detent = .height(next) }
    }

    private func row(_ entry: TodoEntry, showsDay: Bool = false) -> some View {
        let todo = todos.todo(entry)
        return TodoRow(entry: entry, showsDay: showsDay, onToggle: { todos.toggle(entry) }, onEdit: todo.map { todo in { desk.draft = TodoDraft(todo) } })
            .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 16))
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if let todo {
                    Button("Löschen", systemImage: "trash", role: .destructive) {
                        withAnimation(.planEdit) { todos.remove(todo.id) }
                    }
                }
            }
    }

    private var bottom: some View {
        VStack(spacing: 12) {
            if let removed = todos.lastRemoval { TodoUndo(todos: todos, removed: removed) }
            Button { desk.draft = TodoDraft(day: todos.today, today: todos.today) } label: {
                Label("Neues To-do", systemImage: "plus")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .accessibilityIdentifier("todo-new")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        // Rows fade out behind the button instead of showing again below it.
        .background {
            let color = Color(uiColor: .systemGroupedBackground)
            LinearGradient(stops: [.init(color: color.opacity(0), location: 0), .init(color: color, location: 0.45)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -16)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    // MARK: Permission

    /// Only when there is something to remind of. Also for times that were set on the iPad.
    private func needsPermission(_ day: TodoStore.Day) -> Bool {
        guard let reminders, reminders.permission != .allowed else { return false }
        return !Reminder.all(in: todos).isEmpty
    }

    private var permission: some View {
        Section {
            Button {
                if reminders?.permission == .denied {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } else {
                    Task {
                        await reminders?.ask()
                        reminders?.update(todos)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bell.slash").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Erinnerungen sind aus").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                        Text(reminders?.permission == .denied ? "In den Einstellungen erlauben" : "Mitteilungen erlauben")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 44)
            }
            .accessibilityIdentifier("todos-permission")
        }
    }
}

/// Brings a deleted to-do back for a moment.
struct TodoUndo: View {
    let todos: TodoStore
    let removed: Todo

    var body: some View {
        UndoPill(message: "To-do gelöscht") {
            withAnimation(.planEdit) { todos.undoRemoval() }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: removed.changedAt) {
            try? await Task.sleep(for: .seconds(LaunchScenario.undoSeconds))
            guard !Task.isCancelled else { return }
            withAnimation(.planEdit) { todos.dismissUndo(removed.id) }
        }
    }
}

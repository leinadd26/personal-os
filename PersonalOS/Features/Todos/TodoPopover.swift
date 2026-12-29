import SwiftUI

/// The pill in the planner with the to-dos of the shown day. The plan below keeps its place and its width.
struct DayTodosButton: View {
    let day: CalendarDay
    let todos: TodoStore
    let desk: TodoDesk

    var body: some View {
        TodoPill(count: todos.day(day).openCount) { desk.showList() }
            .popover(isPresented: Binding(get: { desk.isListOpen }, set: { if !$0 { close() } }), arrowEdge: .top) {
                TodoPopover(day: day, todos: todos, desk: desk)
                    .presentationCompactAdaptation(.popover)
            }
    }

    private func close() {
        desk.closeList()
        desk.draft = nil
        todos.dismissUndo()
    }
}

private struct TodoPopover: View {
    let day: CalendarDay
    let todos: TodoStore
    let desk: TodoDesk

    @State private var showsDone = false
    @State private var quickTitle = ""
    @State private var height: CGFloat = 220
    @FocusState private var isQuickFocused: Bool

    private var isPast: Bool { day < todos.today }

    var body: some View {
        Group {
            if let draft = desk.draft { form(draft) } else { list }
        }
        .frame(width: 360)
        .animation(.pageChange, value: desk.draft?.id)
        .environment(\.locale, Locale(identifier: "de_DE"))
    }

    private func form(_ draft: TodoDraft) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TodoForm(draft: Binding(get: { desk.draft ?? draft }, set: { if desk.draft != nil { desk.draft = $0 } }), todos: todos) {
                desk.draft = nil
            } onSaved: { _ in
                quickTitle = ""
                desk.draft = nil
            }
            if draft.time != nil {
                Text("Die Erinnerung kommt auf deinem iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let original = draft.original {
                Divider()
                Button("Löschen", systemImage: "trash", role: .destructive) {
                    withAnimation(.planEdit) {
                        desk.draft = nil
                        todos.remove(original.id)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .frame(minHeight: 32)
                .accessibilityIdentifier("todo-delete")
            }
        }
        .padding(20)
    }

    private var list: some View {
        let content = todos.day(day)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("To-dos")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("\(todos.dayTitle(day)) · \(content.openCount == 0 ? "nichts offen" : "\(content.openCount) offen")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("todos-summary")
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 8)

            if !content.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        rows(content.open)
                        if !content.overdue.isEmpty {
                            caption("Noch offen")
                            rows(content.overdue, showsDay: true)
                        }
                        rows(content.expected)
                        if !content.done.isEmpty {
                            DoneHeader(count: content.done.count, isExpanded: $showsDone).padding(.leading, 14)
                            if showsDone { rows(content.done).transition(.opacity) }
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
                .frame(height: min(height, 408))
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.automatic)
            }

            if let removed = todos.lastRemoval {
                TodoUndo(todos: todos, removed: removed).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            if isPast {
                if content.isEmpty { Text("Für diesen Tag gab es keine To-dos.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 20) }
                Color.clear.frame(height: 16)
            } else {
                quickEntry
            }
        }
    }

    private func caption(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 14)
            .padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ entries: [TodoEntry], showsDay: Bool = false) -> some View {
        ForEach(entries) { entry in
            let todo = todos.todo(entry)
            TodoRow(entry: entry, showsDay: showsDay, onToggle: { todos.toggle(entry) }, onEdit: todo.map { todo in { edit(TodoDraft(todo)) } })
        }
    }

    /// The field has to let go of the keyboard before the form takes its place.
    private func edit(_ draft: TodoDraft) {
        afterTyping(isQuickFocused) { desk.draft = draft }
    }

    /// Name and Return. The bell opens day and time.
    private var quickEntry: some View {
        HStack(spacing: 4) {
            TextField("Neues To-do", text: $quickTitle)
                .submitLabel(.done)
                .focused($isQuickFocused)
                .onSubmit(add)
                .accessibilityIdentifier("todo-quick")
            Button("Mit Erinnerung", systemImage: "bell") {
                var draft = TodoDraft(day: day)
                draft.title = quickTitle
                draft.time = .suggestion(for: day, now: todos.now())
                edit(draft)
            }
            .foregroundStyle(.secondary)
            .frame(width: 40, height: 44)
            .contentShape(.rect)
            .accessibilityIdentifier("todo-quick-time")
            Button("Hinzufügen", systemImage: "plus.circle.fill", action: add)
                .font(.title2)
                .foregroundStyle(isBlank ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.indigo))
                .frame(width: 40, height: 44)
                .contentShape(.rect)
                .disabled(isBlank)
                .accessibilityIdentifier("todo-quick-add")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: 48)
        .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 16, style: .continuous))
        .padding(16)
    }

    private var isBlank: Bool { quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func add() {
        guard !isBlank else { return }
        var draft = TodoDraft(day: day)
        draft.title = quickTitle
        quickTitle = ""
        withAnimation(.planEdit) { _ = todos.save(draft) }
        // The next one can follow right away.
        isQuickFocused = true
    }
}

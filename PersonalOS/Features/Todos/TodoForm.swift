import SwiftUI

/// Title, day and an optional time. Writes a new to-do or changes an old one.
struct TodoForm: View {
    @Binding var draft: TodoDraft
    let todos: TodoStore
    let onCancel: () -> Void
    /// After saving. The time tells whether a reminder is wanted.
    let onSaved: (TodoDraft) -> Void

    @FocusState private var isFocused: Bool
    /// Return or the button were tapped although something is still wrong.
    @State private var wasRefused = false
    @State private var isSaved = false

    private var isNew: Bool { draft.original == nil }
    private var problem: TodoDraft.Problem? { todos.problem(draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button("Abbrechen", role: .cancel, action: onCancel)
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("todo-cancel")
                Spacer()
                Button(isNew ? "Hinzufügen" : "Sichern") { save(draft) }
                    .buttonStyle(.glassProminent)
                    .tint(.indigo)
                    .disabled(problem == .empty)
                    .accessibilityIdentifier("todo-save")
            }
            .fontWeight(.semibold)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)

            TextField("Was möchtest du erledigen?", text: $draft.title, axis: .vertical)
                .font(.title3.weight(.medium))
                .lineLimit(1...3)
                .submitLabel(.done)
                .focused($isFocused)
                .padding(.vertical, 4)
                // A field with several lines takes Return as a new line. Here it saves.
                .onChange(of: draft.title) { _, title in
                    if title.contains(where: \.isNewline) {
                        draft.title = title.filter { !$0.isNewline }
                        save(draft)
                    } else if title.count > TodoStore.titleLimit {
                        draft.title = String(title.prefix(TodoStore.titleLimit))
                    }
                }
                .accessibilityIdentifier("todo-title")

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { when }
                VStack(alignment: .leading, spacing: 10) { when }
            }

            if problem == .timeHasPassed {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Diese Uhrzeit ist schon vorbei. Wähle eine spätere oder sichere ohne Erinnerung.")
                        .font(.footnote)
                        .foregroundStyle(wasRefused ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("todo-past")
                    Button("Ohne Erinnerung sichern") {
                        var plain = draft
                        plain.time = nil
                        save(plain)
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(.indigo)
                    .disabled(draft.trimmedTitle.isEmpty)
                    .accessibilityIdentifier("todo-without-time")
                }
                .transition(.opacity)
            }
        }
        .animation(.pageChange, value: problem == .timeHasPassed)
        .animation(.pageChange, value: draft.time == nil)
        .sensoryFeedback(.warning, trigger: wasRefused) { _, new in new }
        .sensoryFeedback(.success, trigger: isSaved) { _, new in new }
        .task { isFocused = isNew }
    }

    @ViewBuilder
    private var when: some View {
        DatePicker("Datum", selection: day, in: firstDay..., displayedComponents: .date)
            .labelsHidden()
            .accessibilityIdentifier("todo-day")
        if draft.time != nil {
            HStack(spacing: 2) {
                DatePicker("Uhrzeit", selection: time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityIdentifier("todo-time")
                Button("Uhrzeit entfernen", systemImage: "xmark.circle.fill") { draft.time = nil }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.tertiary)
                    .buttonStyle(.plain)
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
                    .accessibilityIdentifier("todo-time-remove")
            }
        } else {
            Button { draft.time = .suggestion(for: draft.day, now: todos.now()) } label: {
                Label("Erinnern", systemImage: "bell")
                    .font(.body)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(.fill.tertiary, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("todo-time-add")
        }
    }

    private func save(_ draft: TodoDraft) {
        guard todos.save(draft) else { return wasRefused = problem != .empty }
        isSaved = true
        isFocused = false
        onSaved(draft)
    }

    /// A day that has passed can stay, but not be chosen.
    private var firstDay: Date { min(todos.today, draft.original?.day ?? todos.today, draft.day).date(at: ClockTime(hour: 0, minute: 0)) }
    private var day: Binding<Date> { $draft.day.asDate }
    private var time: Binding<Date> { $draft.time.asDate(or: ClockTime(hour: 9, minute: 0)) }
}

extension Binding where Value == CalendarDay {
    /// For the system's pickers. Noon, so that no change of the clocks reaches another day.
    @MainActor var asDate: Binding<Date> {
        Binding<Date>(
            get: { wrappedValue.date(at: ClockTime(hour: 12, minute: 0)) },
            set: { wrappedValue = CalendarDay($0) }
        )
    }
}

extension Binding where Value == ClockTime? {
    @MainActor func asDate(or start: ClockTime) -> Binding<Date> {
        // A day without a change of the clocks, so that every time exists.
        let day = CalendarDay(year: 2026, month: 1, day: 15)
        return Binding<Date>(
            get: { day.date(at: wrappedValue ?? start) },
            set: { wrappedValue = ClockTime($0) }
        )
    }
}

/// The form as a sheet of its own on the iPhone. As high as it needs to be, right above the keyboard.
struct TodoFormSheet: View {
    let desk: TodoDesk
    let todos: TodoStore
    let reminders: Reminders?

    @State private var height: CGFloat = 190

    var body: some View {
        ScrollView {
            if let draft = desk.draft {
                TodoForm(draft: Binding(get: { desk.draft ?? draft }, set: { if desk.draft != nil { desk.draft = $0 } }), todos: todos) {
                    desk.draft = nil
                } onSaved: { saved in
                    desk.draft = nil
                    if saved.time != nil, let reminders {
                        // Whatever the answer is, the to-do is already saved.
                        Task {
                            await reminders.ask()
                            reminders.update(todos)
                        }
                    }
                }
                .padding(20)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.hidden)
        // Swiping down by accident must not throw away what was written.
        .interactiveDismissDisabled(desk.draft?.trimmedTitle.isEmpty == false)
        .environment(\.locale, Locale(identifier: "de_DE"))
    }
}

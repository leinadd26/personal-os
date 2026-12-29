import SwiftUI

/// Title, day and an optional time. Writes a new to-do or changes an old one.
struct TodoForm: View {
    @Binding var draft: TodoDraft
    let todos: TodoStore
    /// Only where reminders are shown.
    var reminders: Reminders?
    let onCancel: () -> Void
    /// After saving. The time tells whether a reminder is wanted.
    let onSaved: (TodoDraft) -> Void

    private enum Choice { case day, time }

    @State private var isFocused: Bool
    /// What is being chosen in place of the keyboard.
    @State private var choice: Choice?
    /// Where the wheel stands. Counts only once it is taken over.
    @State private var wheel: ClockTime
    /// Return or the button were tapped although something is still wrong.
    @State private var wasRefused = false
    @State private var isSaved = false

    init(
        draft: Binding<TodoDraft>, todos: TodoStore, reminders: Reminders? = nil, picksTime: Bool = false,
        onCancel: @escaping () -> Void, onSaved: @escaping (TodoDraft) -> Void
    ) {
        _draft = draft
        self.todos = todos
        self.reminders = reminders
        self.onCancel = onCancel
        self.onSaved = onSaved
        let value = draft.wrappedValue
        _isFocused = State(initialValue: value.original == nil && !picksTime)
        _choice = State(initialValue: picksTime ? .time : nil)
        _wheel = State(initialValue: value.time ?? .suggestion(for: value.day, now: todos.now()))
    }

    private var isNew: Bool { draft.original == nil }
    private var problem: TodoDraft.Problem? { todos.problem(draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            actions
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)

            TodoField(
                placeholder: "Was möchtest du erledigen?", text: draft.title, marks: draft.passages, isFocused: $isFocused,
                onChange: { write($0) },
                onReturn: { text in
                    write(text)
                    save(draft)
                }
            )
            .padding(.vertical, 4)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { when }
                VStack(alignment: .leading, spacing: 10) { when }
            }

            switch choice {
            case .time: timeWheel
            case .day: calendar
            case nil: hints
            }
        }
        .animation(.pageChange, value: problem == .timeHasPassed)
        .animation(.pageChange, value: draft.time == nil)
        .animation(.pageChange, value: choice)
        .sensoryFeedback(.warning, trigger: wasRefused) { _, new in new }
        .sensoryFeedback(.success, trigger: isSaved) { _, new in new }
        // Back in the text means the choice is over.
        .onChange(of: isFocused) { _, isFocused in if isFocused { choice = nil } }
    }

    // MARK: Parts

    /// While something is chosen, the two buttons belong to it.
    @ViewBuilder
    private var actions: some View {
        if let choice {
            HStack {
                Button("Zurück", role: .cancel) { self.choice = nil }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("todo-choice-cancel")
                Spacer()
                Button("Übernehmen") {
                    if choice == .time { draft.time = wheel }
                    self.choice = nil
                }
                .buttonStyle(.glassProminent)
                .tint(.indigo)
                .accessibilityIdentifier("todo-choice-done")
            }
        } else {
            HStack {
                Button("Abbrechen", role: .cancel) { close(onCancel) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("todo-cancel")
                Spacer()
                Button(isNew ? "Hinzufügen" : "Sichern") { save(draft) }
                    .buttonStyle(.glassProminent)
                    .tint(.indigo)
                    .disabled(problem == .empty)
                    .accessibilityIdentifier("todo-save")
            }
        }
    }

    @ViewBuilder
    private var when: some View {
        Button { choose(.day) } label: {
            Label(todos.shortDayTitle(draft.day), systemImage: "calendar")
                .modifier(TodoChip(isChosen: choice == .day))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Datum")
        .accessibilityValue(todos.dayTitle(draft.day))
        .accessibilityIdentifier("todo-day")

        if let time = draft.time {
            HStack(spacing: 0) {
                Button { choose(.time) } label: {
                    Label(time.title, systemImage: isMuted ? "bell.slash.fill" : "bell.fill")
                        .monospacedDigit()
                        .padding(.leading, 14)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Erinnerung")
                .accessibilityValue("\(time.title) Uhr")
                .accessibilityIdentifier("todo-time")
                Button("Uhrzeit entfernen", systemImage: "xmark.circle.fill") {
                    draft.time = nil
                    if choice == .time { choice = nil }
                }
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .symbolRenderingMode(.hierarchical)
                // Stays inside its area, clear of the time.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("todo-time-remove")
            }
            .buttonStyle(.plain)
            .fontWeight(.medium)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Color.todoText)
            .background(Color.todoSurfaceTop, in: .capsule)
            .overlay { Capsule().strokeBorder(Color.todoRim.opacity(choice == .time ? 0.9 : 0.35)) }
        } else {
            Button { choose(.time) } label: {
                Label("Erinnern", systemImage: "bell")
                    .modifier(TodoChip(isChosen: choice == .time))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("todo-time-add")
        }
    }

    private var timeWheel: some View {
        DatePicker("Uhrzeit", selection: $wheel.asDate, displayedComponents: .hourAndMinute)
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .frame(height: 190)
            .clipped()
            .accessibilityIdentifier("todo-time-wheel")
            .transition(.opacity)
    }

    private var calendar: some View {
        // A tap on a day is the whole choice.
        DatePicker(
            "Datum",
            selection: Binding(get: { $draft.day.asDate.wrappedValue }, set: { date in
                $draft.day.asDate.wrappedValue = date
                choice = nil
            }),
            in: firstDay...,
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .tint(.indigo)
        .accessibilityIdentifier("todo-calendar")
        .transition(.opacity)
    }

    @ViewBuilder
    private var hints: some View {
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
        } else if draft.time != nil, isMuted {
            Text("Mitteilungen sind aus. Die Uhrzeit wird gesichert, aber du wirst nicht erinnert.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("todo-muted")
        }
    }

    private var isMuted: Bool { reminders?.permission == .denied }

    // MARK: Actions

    private func write(_ text: String) {
        var next = draft
        next.write(text, at: todos.now())
        // Only what will be stored counts, not the words that become a day or a time.
        let excess = next.trimmedTitle.count - TodoStore.titleLimit
        if excess > 0 { next.write(String(text.dropLast(excess)), at: todos.now()) }
        draft = next
    }

    /// The choice takes the place of the keyboard, which only returns with a tap into the text.
    private func choose(_ next: Choice) {
        if next == .time, choice != .time { wheel = draft.time ?? .suggestion(for: draft.day, now: todos.now()) }
        isFocused = false
        choice = choice == next ? nil : next
    }

    private func save(_ draft: TodoDraft) {
        guard todos.save(draft) else { return wasRefused = problem != .empty }
        isSaved = true
        close { onSaved(draft) }
    }

    /// The keyboard lets go before the field disappears.
    private func close(_ then: () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        isFocused = false
        then()
    }

    /// A day that has passed can stay, but not be chosen.
    private var firstDay: Date { min(todos.today, draft.original?.day ?? todos.today, draft.day).date(at: ClockTime(hour: 0, minute: 0)) }
}

private struct TodoChip: ViewModifier {
    let isChosen: Bool

    func body(content: Content) -> some View {
        content
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color(uiColor: .tertiarySystemFill), in: .capsule)
            .overlay { Capsule().strokeBorder(Color.todoRim.opacity(isChosen ? 0.9 : 0)) }
            .contentShape(.capsule)
    }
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

extension Binding where Value == ClockTime {
    @MainActor var asDate: Binding<Date> {
        Binding<ClockTime?>(get: { wrappedValue }, set: { if let time = $0 { wrappedValue = time } }).asDate(or: wrappedValue)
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
                TodoForm(draft: Binding(get: { desk.draft ?? draft }, set: { if desk.draft != nil { desk.draft = $0 } }), todos: todos, reminders: reminders) {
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
        // Quiet behind text and controls, whatever colour the page below has.
        .presentationBackground(Color(uiColor: .systemGroupedBackground))
        // Swiping down by accident must not throw away what was written.
        .interactiveDismissDisabled(desk.draft?.title.isEmpty == false)
        .environment(\.locale, Locale(identifier: "de_DE"))
    }
}

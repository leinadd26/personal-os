import SwiftUI

/// Rhythm, next date and reminder of one routine, and what follows from them in the calendar.
struct RoutineDetail: View {
    let todos: TodoStore
    let routine: Routine
    let isUpright: Bool
    let onRename: () -> Void

    /// Stays open even if the interval happens to equal one of the others.
    @State private var isCustom: Bool

    init(todos: TodoStore, routine: Routine, isUpright: Bool, onRename: @escaping () -> Void) {
        (self.todos, self.routine, self.isUpright, self.onRename) = (todos, routine, isUpright, onRename)
        _isCustom = State(initialValue: Repeat(routine.schedule.rule) == .custom)
    }

    private var schedule: Routine.Schedule { routine.schedule }
    private var choice: Repeat { isCustom ? .custom : Repeat(schedule.rule) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isUpright ? 32 : 28) {
                PlanHeader(title: routine.name, isUpright: isUpright) {
                    Button("Umbenennen", action: onRename)
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .accessibilityIdentifier("routine-rename")
                    MoreMenu { RoutineActions(todos: todos, id: routine.id, onRename: onRename) }
                }
                if routine.isPaused { paused }
                rhythm
                if !routine.isPaused { preview.transition(.opacity) }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        // Another device may have changed it.
        .onChange(of: schedule.rule) { _, rule in if Repeat(rule) == .custom { isCustom = true } }
    }

    private var paused: some View {
        HStack(spacing: 14) {
            Image(systemName: "pause.circle").font(.title3).foregroundStyle(.secondary)
            Text("Pausiert. Bis du fortsetzt, kommt kein neuer Termin.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Button("Fortsetzen") { withAnimation(.planEdit) { todos.setPaused(routine.id, false) } }
                .fontWeight(.semibold)
                .tint(.indigo)
                .accessibilityIdentifier("routine-resume")
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 56)
        .background(Color.blockBackground, in: .rect(cornerRadius: Metrics.blockCornerRadius, style: .continuous))
    }

    // MARK: Rhythm

    private var rhythm: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                row("Wiederholen") {
                    Picker("Wiederholen", selection: Binding(get: { choice }, set: { choose($0) })) {
                        ForEach(Repeat.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("routine-repeat")
                }
                if choice == .custom {
                    line
                    row("Alle") { IntervalField(rule: schedule.rule, todos: todos) { rule in set(rule) } }
                        .transition(.opacity)
                }
                line
                row("Berechnung") {
                    Picker("Berechnung", selection: Binding(get: { schedule.basis }, set: { basis in edit { todos.setBasis(routine.id, basis) } })) {
                        Text("Fester Zeitplan").tag(Routine.Basis.fixed)
                        Text("Nach Erledigung").tag(Routine.Basis.completion)
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("routine-basis")
                }
                if !routine.isPaused {
                    line
                    row(todos.due(routine) < todos.today ? "Noch offen seit" : "Nächster Termin") {
                        DatePicker("Nächster Termin", selection: nextDate, displayedComponents: .date)
                            .labelsHidden()
                            .accessibilityIdentifier("routine-next")
                    }
                }
                line
                row("Erinnerung") {
                    Toggle("Erinnerung", isOn: Binding(get: { routine.time != nil }, set: { isOn in
                        edit { todos.setTime(routine.id, isOn ? ClockTime(hour: 9, minute: 0) : nil) }
                    }))
                    .labelsHidden()
                    .tint(.indigo)
                    .accessibilityIdentifier("routine-reminder")
                }
                if routine.time != nil {
                    line
                    row("Uhrzeit") {
                        DatePicker("Uhrzeit", selection: time, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityIdentifier("routine-time")
                    }
                    .transition(.opacity)
                }
            }
            .tint(.secondary)
            .background(Color.blockBackground, in: .rect(cornerRadius: Metrics.blockCornerRadius, style: .continuous))

            if routine.time != nil {
                Text("Die Erinnerung kommt auf deinem iPhone.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .transition(.opacity)
            }
        }
    }

    private var line: some View { Divider().padding(.leading, 20) }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 16) {
            Text(title)
            Spacer(minLength: 8)
            control()
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(minHeight: 56)
    }

    private func edit(_ change: @escaping @MainActor () -> Void) { withAnimation(.planEdit, change) }

    private func choose(_ choice: Repeat) {
        edit {
            isCustom = choice == .custom
            if let rule = choice.rule { todos.setRule(routine.id, rule) }
        }
    }

    private func set(_ rule: RepeatRule) {
        edit {
            isCustom = true
            todos.setRule(routine.id, rule)
        }
    }

    private var nextDate: Binding<Date> {
        Binding(get: { todos.due(routine) }, set: { day in edit { todos.setNextDate(routine.id, day) } }).asDate
    }

    private var time: Binding<Date> {
        Binding(get: { routine.time }, set: { todos.setTime(routine.id, $0) }).asDate(or: ClockTime(hour: 9, minute: 0))
    }

    // MARK: Preview

    private var preview: some View {
        let dates = todos.nextDates(routine)
        return VStack(alignment: .leading, spacing: 16) {
            Text("Im Kalender")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 0) {
                ForEach(dates.indices, id: \.self) { index in
                    DateStep(day: dates[index], isFirst: index == 0, isBinding: index == 0 || schedule.basis == .fixed)
                        .frame(maxWidth: .infinity)
                }
            }
            .background(alignment: .top) { thread }
            Text(schedule.basis == .fixed
                ? "Die Termine bleiben gleich, auch wenn du die Aufgabe später erledigst."
                : "Die Folgetermine verschieben sich mit dem Tag der Erledigung.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 4)
    }

    /// Joins the circles' middles, behind them.
    private var thread: some View {
        GeometryReader { area in
            Path { path in
                path.move(to: CGPoint(x: area.size.width / 8, y: DateStep.size / 2))
                path.addLine(to: CGPoint(x: area.size.width * 7 / 8, y: DateStep.size / 2))
            }
            .stroke(.tertiary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 6]))
        }
        .accessibilityHidden(true)
    }
}

/// The four entries of "Wiederholen".
private enum Repeat: CaseIterable {
    case daily, weekly, biweekly, custom

    init(_ rule: RepeatRule) {
        self = Self.allCases.first { $0.rule == rule } ?? .custom
    }

    var rule: RepeatRule? {
        switch self {
        case .daily: .daily
        case .weekly: .weekly
        case .biweekly: .biweekly
        case .custom: nil
        }
    }

    var title: String {
        switch self {
        case .daily: "Täglich"
        case .weekly: "Wöchentlich"
        case .biweekly: "Alle 2 Wochen"
        case .custom: "Eigener Rhythmus …"
        }
    }
}

private struct DateStep: View {
    static let size: CGFloat = 60

    let day: CalendarDay
    let isFirst: Bool
    /// Otherwise it is only expected.
    let isBinding: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text("\(day.day)")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(day.day)))
                .foregroundStyle(isFirst ? Color.white : isBinding ? .primary : .secondary)
                .frame(width: Self.size, height: Self.size)
                .background {
                    // Covers the thread behind it.
                    Circle().fill(Color.pageBackground).padding(-5)
                    Circle().fill(isFirst ? Color.indigo : Color.blockBackground)
                    if !isBinding { Circle().strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])) }
                }
            VStack(spacing: 0) {
                Text(day.shortWeekday).fontWeight(isFirst ? .semibold : .regular)
                Text(day.shortMonth).foregroundStyle(.secondary)
            }
            .font(.footnote)
            .foregroundStyle(isFirst ? .primary : .secondary)
            .contentTransition(.opacity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.fullTitle)
        .accessibilityValue(isFirst ? "Nächster Termin" : isBinding ? "" : "Voraussichtlich")
        .accessibilityIdentifier("routine-date")
    }
}

/// "− 4 + Tage". The number can also be typed.
private struct IntervalField: View {
    let rule: RepeatRule
    let todos: TodoStore
    let onChange: (RepeatRule) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                step("minus", "Weniger", by: -1)
                TextField("Anzahl", text: $text)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .monospacedDigit()
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .frame(width: 48)
                    .focused($isFocused)
                    .onSubmit { isFocused = false }
                    .accessibilityIdentifier("routine-count")
                step("plus", "Mehr", by: 1)
            }
            .background(.fill.tertiary, in: .capsule)
            Picker("Einheit", selection: Binding(get: { rule.unit }, set: { onChange(RepeatRule(unit: $0, count: rule.count)) })) {
                ForEach(RepeatRule.Unit.allCases, id: \.self) { Text($0.title(rule.count)).tag($0) }
            }
            .labelsHidden()
            .accessibilityIdentifier("routine-unit")
        }
        .onAppear { text = "\(rule.count)" }
        .onChange(of: rule.count) { _, count in if Int(text) != count { text = "\(count)" } }
        .onChange(of: text) { _, new in
            let digits = String(new.filter(\.isNumber).prefix(3))
            if digits != new { text = digits }
            // Applies while typing. Nothing and zero wait for a real number.
            if let count = Int(digits), RepeatRule.counts.contains(count), count != rule.count { onChange(RepeatRule(unit: rule.unit, count: count)) }
        }
        .onChange(of: isFocused) { _, isFocused in
            todos.isTyping = isFocused
            if !isFocused { text = "\(rule.count)" }
        }
        .onDisappear { todos.isTyping = false }
    }

    private func step(_ symbol: String, _ title: String, by change: Int) -> some View {
        Button(title, systemImage: symbol) { onChange(RepeatRule(unit: rule.unit, count: rule.count + change)) }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .frame(width: 40, height: 40)
            .contentShape(.rect)
            .buttonRepeatBehavior(.enabled)
            .disabled(!RepeatRule.counts.contains(rule.count + change))
            .accessibilityIdentifier(change < 0 ? "routine-less" : "routine-more")
    }
}

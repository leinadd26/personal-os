import SwiftUI

/// A whole month on one page. Every cell has the same size, whatever the days contain.
struct MonthView: View {
    let planner: PlannerStore
    var todos = TodoStore()
    let onOpen: (CalendarDay) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let spacing: CGFloat = 8

    var body: some View {
        VStack(spacing: 16) {
            header
            VStack(spacing: 8) {
                weekdays
                grid
                    .id(planner.month)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: horizontalSizeClass == .compact))
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(planner.month.title)
                .font(.largeTitle.bold())
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("month-title")
            contentMenu
            Spacer(minLength: 0)
            monthButton("Vorheriger Monat", "chevron.left", by: -1).accessibilityIdentifier("month-previous")
            monthButton("Nächster Monat", "chevron.right", by: 1).accessibilityIdentifier("month-next")
        }
    }

    private var contentMenu: some View {
        Menu {
            Picker("Kalender zeigt", selection: Binding(get: { planner.monthContent }, set: { content in
                withAnimation(.pageChange) { planner.monthContent = content }
            })) {
                ForEach(PlannerStore.MonthContent.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Text(planner.monthContent.title)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Color(uiColor: .tertiarySystemFill), in: .capsule)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Kalender zeigt")
        .accessibilityValue(planner.monthContent.title)
        .accessibilityIdentifier("month-content")
    }

    private func monthButton(_ title: String, _ symbol: String, by months: Int) -> some View {
        Button(title, systemImage: symbol) {
            withAnimation(.easeInOut(duration: 0.22)) {
                planner.showMonth(planner.month.adding(months: months))
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
    }

    private var weekdays: some View {
        HStack(spacing: spacing) {
            ForEach(CalendarMonth.weekdayTitles, id: \.self) { title in
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var grid: some View {
        let weeks = planner.month.weeks
        // Once for the whole month.
        let entries = todos.entries(in: planner.month.firstDay...planner.month.firstDay.adding(days: planner.month.length - 1))
        return GeometryReader { area in
            let width = (area.size.width - 6 * spacing) / 7
            let height = (area.size.height - CGFloat(weeks.count - 1) * spacing) / CGFloat(weeks.count)
            VStack(spacing: spacing) {
                ForEach(weeks.indices, id: \.self) { week in
                    HStack(spacing: spacing) {
                        ForEach(0..<7, id: \.self) { weekday in
                            ZStack {
                                if let day = weeks[week][weekday] { cell(day, entries[day] ?? []) }
                            }
                            .frame(width: max(width, 0), height: max(height, 0))
                        }
                    }
                }
            }
        }
    }

    private func cell(_ day: CalendarDay, _ todos: [TodoEntry]) -> some View {
        Button { onOpen(day) } label: {
            MonthDayCell(
                day: day,
                entry: planner.entries[day],
                todos: todos,
                content: planner.monthContent,
                isToday: day == planner.today,
                isPast: day < planner.today,
                isSelected: day == planner.selectedDay
            )
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityIdentifier("day-\(day.id)")
    }
}

/// One day of the month. Shows as much as fits its fixed size.
struct MonthDayCell: View {
    let day: CalendarDay
    let entry: DayEntry?
    var todos: [TodoEntry] = []
    var content = PlannerStore.MonthContent.blocks
    let isToday: Bool
    let isPast: Bool
    let isSelected: Bool

    @Environment(LibraryStore.self) private var library

    var body: some View {
        GeometryReader { area in
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    number
                    Spacer(minLength: 0)
                    if content == .blocks, openCount > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "circle").imageScale(.small)
                            Text("\(openCount)").monospacedDigit()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.todoRim)
                        .padding(.trailing, entry == nil ? 0 : 6)
                    }
                    if content == .blocks, let entry {
                        Image(systemName: entry.status.symbol)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(entry.status == .planned ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    }
                }
                if content == .todos {
                    MonthTodoSummary(entries: todos, showsNames: area.size.width >= 84)
                } else if let entry {
                    MonthDaySummary(summary: DaySummary(entry.plan, current: { library.current($0) }), showsNames: area.size.width >= 84)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
        }
        .opacity(isPast ? 0.6 : 1)
        .background(Color.blockBackground.opacity(isEmpty ? 0.45 : 1), in: shape)
        .overlay {
            if isSelected { shape.strokeBorder(Color.accentColor, lineWidth: 2) }
        }
        .clipShape(shape)
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var openCount: Int { todos.count { $0.state == .open } }
    private var isEmpty: Bool { content == .blocks ? entry == nil : todos.isEmpty }

    private var number: some View {
        Text("\(day.day)")
            .font(.subheadline.weight(isToday ? .bold : .medium))
            .monospacedDigit()
            .foregroundStyle(isToday ? Color.white : Color.primary)
            .frame(minWidth: 24, minHeight: 24)
            .background(isToday ? Color.accentColor : .clear, in: .circle)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    private var accessibilityText: String {
        var parts = [day.title]
        if isToday { parts.append("Heute") }
        if let entry {
            let summary = DaySummary(entry.plan, current: { library.current($0) })
            parts += [entry.status.title, summary.countText]
            parts += summary.top(3).map { "\($0.count) mal \($0.name)" }
        } else {
            parts.append("Kein Plan")
        }
        if content == .todos {
            parts += todos.map { "\($0.title)\($0.isRoutine ? ", Routine" : "")\($0.isDone ? ", erledigt" : "")" }
        } else if openCount > 0 {
            parts.append(openCount == 1 ? "1 To-do offen" : "\(openCount) To-dos offen")
        }
        return parts.joined(separator: ", ")
    }
}

private struct MonthDaySummary: View {
    let summary: DaySummary
    let showsNames: Bool

    var body: some View {
        if summary.blockCount > 0 {
            if showsNames {
                ViewThatFits(in: .vertical) {
                    groups(3)
                    groups(2)
                    groups(1)
                    Text(summary.countText).modifier(SummaryLine())
                }
            } else {
                Text("\(summary.blockCount)").modifier(SummaryLine())
            }
        }
    }

    private func groups(_ limit: Int) -> some View {
        let shown = summary.top(limit)
        let remaining = summary.remaining(besides: shown)
        return VStack(alignment: .leading, spacing: 1) {
            ForEach(shown) { group in
                HStack(spacing: 4) {
                    Image(systemName: group.activity?.symbol ?? group.kind.symbol)
                        .font(.caption2)
                        .foregroundStyle(group.kind.tint)
                        .frame(width: 16)
                    // The count comes first, so that a long name never cuts it off.
                    Text(group.count > 1 ? "\(group.count)× \(group.name)" : group.name)
                        .foregroundStyle(Color.chosenValue)
                }
                .modifier(SummaryLine())
            }
            if remaining > 0 {
                Text("+\(remaining) weitere")
                    .foregroundStyle(.secondary)
                    .modifier(SummaryLine())
            }
        }
    }
}

/// As many names as fit, and how many are left.
private struct MonthTodoSummary: View {
    let entries: [TodoEntry]
    let showsNames: Bool

    var body: some View {
        if !entries.isEmpty {
            if showsNames {
                ViewThatFits(in: .vertical) {
                    names(10)
                    names(8)
                    names(7)
                    names(6)
                    names(5)
                    names(4)
                    names(3)
                    names(2)
                    names(1)
                    count
                }
            } else {
                count
            }
        }
    }

    private var count: some View {
        Text("\(entries.count)").foregroundStyle(Color.chosenValue).modifier(SummaryLine())
    }

    private func names(_ limit: Int) -> some View {
        let shown = entries.prefix(limit)
        return VStack(alignment: .leading, spacing: 1) {
            ForEach(shown) { entry in
                HStack(spacing: 4) {
                    Image(systemName: entry.isDone ? "checkmark" : entry.isRoutine ? "repeat" : "circle")
                        .font(.caption2)
                        .foregroundStyle(entry.state == .open ? AnyShapeStyle(Color.todoRim) : AnyShapeStyle(.secondary))
                        .frame(width: 14)
                    Text(entry.title)
                        .foregroundStyle(entry.state == .open || entry.state == .planned ? AnyShapeStyle(Color.chosenValue) : AnyShapeStyle(.secondary))
                }
                .modifier(SummaryLine())
            }
            if entries.count > limit {
                Text("+\(entries.count - limit) weitere")
                    .foregroundStyle(.secondary)
                    .modifier(SummaryLine())
            }
        }
    }
}

private extension PlannerStore.MonthContent {
    var title: String {
        switch self {
        case .blocks: "Blöcke"
        case .todos: "To-dos"
        }
    }
}

private struct SummaryLine: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.caption)
            .lineLimit(1)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension DaySummary {
    var countText: String { .blockCount(blockCount) }
}

extension String {
    static func blockCount(_ count: Int) -> String {
        switch count {
        case 0: "Keine Blöcke"
        case 1: "1 Block"
        default: "\(count) Blöcke"
        }
    }
}

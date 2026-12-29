import SwiftUI

/// One entry of a day: tick, name, time. The same on both devices.
struct TodoRow: View {
    let entry: TodoEntry
    /// An entry from another day names the day it was meant for.
    var showsDay = false
    let onToggle: () -> Void
    /// Only single to-dos can be changed here. Routines have their page in the library.
    var onEdit: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggle) {
                TickMark(isDone: entry.isDone, isExpected: !entry.isDone && !entry.canToggle)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!entry.canToggle)
            .accessibilityLabel(entry.title)
            .accessibilityValue(spokenState)
            .accessibilityHint(entry.canToggle ? (entry.isDone ? "Wieder öffnen" : "Abhaken") : "")
            .accessibilityIdentifier("todo-tick-\(entry.title)")

            Button { onEdit?() } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.title)
                            .foregroundStyle(entry.isDone || !entry.canToggle ? .secondary : .primary)
                            .strikethrough(entry.isDone, color: .secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                        if let note {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let time = entry.time {
                        Text(time.title)
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                }
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Not disabled: that would grey out a routine, although it is as open as the rest.
            .allowsHitTesting(onEdit != nil)
            .accessibilityRemoveTraits(onEdit == nil ? .isButton : [])
            .accessibilityLabel([entry.title, entry.time.map { "\($0.title) Uhr" }, note].compactMap(\.self).joined(separator: ", "))
            .accessibilityHint(onEdit == nil ? "" : "Bearbeiten")
            .accessibilityIdentifier("todo-\(entry.title)")
        }
    }

    private var note: String? {
        if showsDay { return entry.isDone ? entry.day.shortTitle : "Offen seit \(entry.day.shortTitle)" }
        return entry.state == .preliminary ? "Voraussichtlich" : nil
    }

    private var spokenState: String {
        switch entry.state {
        case .open: "Offen"
        case .done: "Erledigt"
        case .planned: "Geplant"
        case .preliminary: "Voraussichtlich"
        }
    }
}

/// The circle fills from the middle, then the check draws itself.
private struct TickMark: View {
    let isDone: Bool
    /// Nothing to tick off yet.
    let isExpected: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.6, dash: isExpected ? [2.5, 3] : []))
            Circle()
                .fill(.indigo)
                .scaleEffect(isDone ? 1 : 0.3)
                .opacity(isDone ? 1 : 0)
            CheckShape()
                .trim(from: 0, to: isDone ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .frame(width: 10, height: 8)
        }
        .frame(width: 23, height: 23)
        .animation(.spring(duration: 0.32, bounce: 0.25), value: isDone)
    }
}

private struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

/// The collapsed group of what is done.
struct DoneHeader: View {
    let count: Int
    @Binding var isExpanded: Bool

    var body: some View {
        Button { withAnimation(.pageChange) { isExpanded.toggle() } } label: {
            HStack(spacing: 6) {
                Text("Erledigt · \(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "Ausgeklappt" : "Eingeklappt")
        .accessibilityIdentifier("todos-done")
    }
}

extension TodoStore {
    /// The row glides to its new group.
    func toggle(_ entry: TodoEntry) {
        withAnimation(.spring(duration: 0.45, bounce: 0.12)) { setDone(entry, !entry.isDone) }
    }

    /// "Heute", "Morgen" or the date.
    func dayTitle(_ day: CalendarDay) -> String {
        if day == today { return "Heute" }
        return day == today.adding(days: 1) ? "Morgen" : day.title
    }

    /// "Heute", "Morgen" or "Sa., 2. Jan."
    func shortDayTitle(_ day: CalendarDay) -> String {
        if day == today || day == today.adding(days: 1) { return dayTitle(day) }
        let title = "\(day.shortWeekday)., \(day.shortTitle)"
        // Far away, the date alone would point to the wrong year.
        return abs(today.days(until: day)) > 300 ? "\(title) \(day.year)" : title
    }
}

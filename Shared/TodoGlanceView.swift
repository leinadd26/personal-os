import SwiftUI

/// Today's open to-dos in three lines, for the lock screen. The system gives colour and glass.
struct TodoGlanceView: View {
    let reading: TodoGlanceNote.Reading
    /// "2026-12-29"
    let day: String
    let yesterday: String

    private static let lineCount = 3

    var body: some View {
        content
            // Three lines have to fit. The system doesn't let the widget grow.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch reading {
        case .glance(let glance):
            let open = glance.open(on: day)
            if !open.isEmpty {
                ViewThatFits {
                    list(open).font(.subheadline)
                    list(open).font(.footnote)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(open))
            } else if glance.doneOn == day {
                note("Alles erledigt", "checkmark.circle")
            } else {
                note("Heute steht nichts an", "checkmark.circle")
            }
        case .missing:
            note("Zum Laden Personal OS öffnen", "checklist")
        case .unreachable:
            note("Aufgaben hier nicht verfügbar", "exclamationmark.circle")
        }
    }

    private func list(_ open: [TodoGlance.Item]) -> some View {
        // The last line counts the rest, so it never stands for a single one.
        let shown = open.count > Self.lineCount ? Self.lineCount - 1 : open.count
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(open.prefix(shown).enumerated()), id: \.offset) { _, item in
                line {
                    Image(systemName: "circle").imageScale(.small)
                } text: {
                    Text(item.title).fontWeight(.medium)
                    Spacer(minLength: 4)
                    if let detail = detail(item) {
                        Text(detail).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            if open.count > shown {
                line {
                    Image(systemName: "circle").imageScale(.small).hidden()
                } text: {
                    Text(rest(open.count - shown)).foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1)
    }

    private func line(@ViewBuilder symbol: () -> some View, @ViewBuilder text: () -> some View) -> some View {
        HStack(spacing: 5) {
            symbol()
            text()
        }
    }

    private func note(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .lineLimit(2)
            .minimumScaleFactor(0.8)
    }

    private func rest(_ count: Int) -> String { "+\(count) weitere Aufgaben" }

    /// The time, or for what was left over the day it was meant for.
    private func detail(_ item: TodoGlance.Item) -> String? {
        if item.day >= day { return item.time }
        if item.day == yesterday { return "Gestern" }
        let parts = item.day.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[2]).\(parts[1])." : nil
    }

    private func spoken(_ open: [TodoGlance.Item]) -> String {
        let shown = open.count > Self.lineCount ? Self.lineCount - 1 : open.count
        var parts = open.prefix(shown).map { item in
            [item.title, detail(item).map { item.day < day ? "offen seit \($0)" : "\($0) Uhr" }].compactMap { $0 }.joined(separator: ", ")
        }
        if open.count > shown { parts.append("und \(open.count - shown) weitere Aufgaben") }
        return "To-dos: " + parts.joined(separator: ". ")
    }
}

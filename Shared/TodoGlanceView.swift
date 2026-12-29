import SwiftUI

/// Today's open to-dos in three lines, for the lock screen. The system gives colour and glass.
struct TodoGlanceView: View {
    let reading: TodoGlanceNote.Reading
    /// "2026-12-29"
    let day: String
    let yesterday: String

    var body: some View {
        content
            // Beyond that not even two lines would fit. The system doesn't let the widget grow.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        switch reading {
        case .glance(let glance):
            let open = glance.open(on: day)
            if glance.isSignedOut {
                note("Nicht angemeldet", "person.crop.circle")
            } else if open.isEmpty {
                note(glance.doneOn == day ? "Alles erledigt" : "Heute nichts offen", "checkmark.circle")
            } else {
                // Smaller before anything is cut off, and two lines before three that don't fit.
                ViewThatFits(in: .vertical) {
                    ViewThatFits(in: .horizontal) {
                        list(open, lines: 3).font(.subheadline)
                        list(open, lines: 3).font(.footnote)
                    }
                    list(open, lines: 3).font(.footnote)
                    list(open, lines: 2).font(.footnote)
                }
                // Hidden on a locked device if the user wants that.
                .privacySensitive()
            }
        case .missing:
            note("Zum Laden Personal OS öffnen", "checklist")
        case .unreachable:
            note("Aufgaben hier nicht verfügbar", "exclamationmark.circle")
        }
    }

    private func list(_ open: [TodoGlance.Item], lines: Int) -> some View {
        // The last line counts the rest, so it never stands for a single one.
        let shown = open.count > lines ? lines - 1 : open.count
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(open.prefix(shown).enumerated()), id: \.offset) { _, item in
                line {
                    Image(systemName: "circle").imageScale(.small)
                } text: {
                    // A little closer together before a name is cut off.
                    Text(item.title)
                        .fontWeight(.medium)
                        .allowsTightening(true)
                        .minimumScaleFactor(0.9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let detail = detail(item) {
                        Text(detail).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            if open.count > shown {
                line {
                    Image(systemName: "circle").imageScale(.small).hidden()
                } text: {
                    Text("+\(open.count - shown) weitere Aufgaben").foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(open, shown: shown))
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

    /// The time, or for what was left over the day it was meant for.
    private func detail(_ item: TodoGlance.Item) -> String? {
        if item.day >= day { return item.time }
        if item.day == yesterday { return "Gestern" }
        let parts = item.day.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[2]).\(parts[1])." : nil
    }

    private func spoken(_ open: [TodoGlance.Item], shown: Int) -> String {
        var parts = open.prefix(shown).map { item in
            [item.title, detail(item).map { item.day < day ? "offen seit \($0)" : "\($0) Uhr" }].compactMap { $0 }.joined(separator: ", ")
        }
        if open.count > shown { parts.append("und \(open.count - shown) weitere Aufgaben") }
        return "To-dos: " + parts.joined(separator: ". ")
    }
}

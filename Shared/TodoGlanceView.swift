import SwiftUI

/// Today's open to-dos for the lock screen. The fewer there are, the larger they stand. The system gives
/// colour and glass.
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
                // The lock screen leaves about 146 × 56 points. Only the height decides, so a long name never
                // makes the others smaller.
                ViewThatFits(in: .vertical) {
                    if open.count == 1 {
                        single(open[0], lines: 3)
                        single(open[0], lines: 3, isTight: true)
                        single(open[0], lines: 2)
                        single(open[0], lines: 1)
                    } else {
                        list(open, lines: 3)
                        list(open, lines: 3, isTight: true)
                        list(open, lines: 2)
                    }
                }
                // Hidden on a locked device if the user wants that.
                .privacySensitive()
            }
        case .missing:
            note("Personal OS einmal öffnen", "checklist")
        case .unreachable:
            note("Aufgaben hier nicht verfügbar", "exclamationmark.circle")
        }
    }

    /// One alone: the name in up to two or three lines, the time below it.
    private func single(_ item: TodoGlance.Item, lines: Int, isTight: Bool = false) -> some View {
        let detail = detail(item), font = isTight ? Font.subheadline.weight(.semibold) : .headline
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "circle").font(.callout.weight(.bold))
            VStack(alignment: .leading, spacing: isTight ? 0 : 1) {
                // The time keeps its place.
                let nameLines = detail == nil ? lines : max(1, lines - 1)
                if nameLines == 1 {
                    name(item.title, fonts: [font, .subheadline.weight(.semibold), .footnote.weight(.semibold)]).lineLimit(1)
                } else {
                    Text(item.title).font(font).lineLimit(nameLines)
                }
                if let detail {
                    Text(item.day < day ? detail : "\(detail) Uhr")
                        .font(isTight ? .footnote : .callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken([item], shown: 1))
    }

    private func list(_ open: [TodoGlance.Item], lines: Int, isTight: Bool = false) -> some View {
        let shown = TodoGlance.shown(of: open.count, lines: lines), rest = open.count - shown
        // Two have the room of three.
        let isRoomy = open.count == 2 && shown == 2 && !isTight
        let font = isRoomy ? Font.callout : isTight ? .footnote : .subheadline
        return VStack(alignment: .leading, spacing: isRoomy ? 6 : isTight ? 0 : 1) {
            ForEach(Array(open.prefix(shown).enumerated()), id: \.offset) { _, item in
                line {
                    name(item.title, fonts: [font, .subheadline, .footnote])
                    if let detail = detail(item) {
                        Text(detail).font(.footnote).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            if rest > 0 {
                line(hasCircle: false) {
                    ViewThatFits(in: .horizontal) {
                        Text(rest == 1 ? "+1 weitere Aufgabe" : "+\(rest) weitere Aufgaben")
                        Text("+\(rest) weitere")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .font(font)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(open, shown: shown))
    }

    /// A name that only just doesn't fit gets a little smaller, for itself. A longer one is cut off in
    /// the size of the others.
    private func name(_ title: String, fonts: [Font]) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach(fonts.indices, id: \.self) { Text(title).font(fonts[$0]) }
            Text(title).font(fonts[0]).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(hasCircle: Bool = true, @ViewBuilder text: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "circle").imageScale(.small).opacity(hasCircle ? 1 : 0)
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
        if open.count > shown { parts.append(open.count - shown == 1 ? "und eine weitere Aufgabe" : "und \(open.count - shown) weitere Aufgaben") }
        return "To-dos: " + parts.joined(separator: ". ")
    }
}

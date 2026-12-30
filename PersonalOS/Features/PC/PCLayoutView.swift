import SwiftUI

/// The monitors as they stand on the desk, each with its windows at their real places.
struct PCLayoutView: View {
    let layout: PCLayout
    var spacing: CGFloat = 14
    /// A single monitor would fill the whole width otherwise.
    var maxMonitorWidth: CGFloat = 400
    /// Softly lit while its workspace is running.
    var isLit = true

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(layout.rows.enumerated()), id: \.offset) { _, row in
                ProportionalRow(spacing: spacing) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, monitor in
                        PCMonitorView(monitor: monitor, isLit: isLit).layoutValue(key: ProportionalRow.Share.self, value: monitor.width)
                    }
                }
                .frame(maxWidth: maxMonitorWidth * CGFloat(row.count) + spacing * CGFloat(row.count - 1))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shares the width in the proportions of the real monitors.
private struct ProportionalRow: Layout {
    struct Share: LayoutValueKey { static let defaultValue = 1.0 }

    let spacing: CGFloat

    private func widths(_ total: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let shares = subviews.map { max(0.01, $0[Share.self]) }
        let sum = shares.reduce(0, +), free = max(0, total - spacing * CGFloat(max(0, subviews.count - 1)))
        return shares.map { free * $0 / sum }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 320
        let heights = zip(widths(width, subviews), subviews).map { $1.sizeThatFits(.init(width: $0, height: nil)).height }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        // All stand on the same desk.
        for (width, view) in zip(widths(bounds.width, subviews), subviews) {
            view.place(at: CGPoint(x: x, y: bounds.maxY), anchor: .bottomLeading, proposal: .init(width: width, height: nil))
            x += width + spacing
        }
    }
}

private struct PCMonitorView: View {
    let monitor: PCLayout.Monitor
    let isLit: Bool

    private let screen = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .aspectRatio(min(4, max(0.4, monitor.width / max(0.01, monitor.height))), contentMode: .fit)
                .overlay {
                    GeometryReader { area in
                        ZStack(alignment: .topLeading) {
                            ForEach(Array(monitor.windows.enumerated()), id: \.offset) { _, window in
                                PCWindowView(app: window.app)
                                    .padding(1.5)
                                    .frame(width: max(12, area.size.width * window.width), height: max(12, area.size.height * window.height))
                                    .offset(x: area.size.width * window.x, y: area.size.height * window.y)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 9, style: .continuous))
                    .padding(3)
                }
                .background(Color.blockBackground, in: screen)
                .overlay { screen.strokeBorder(.primary.opacity(0.28), lineWidth: 1) }
                .background {
                    screen
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .blur(radius: 14)
                        .opacity(isLit ? 0.45 : 0)
                        .padding(-3)
                }
            Rectangle()
                .fill(.primary.opacity(0.22))
                .frame(width: 26, height: 9)
            Capsule()
                .fill(.primary.opacity(0.32))
                .frame(width: 62, height: 3)
            Text(monitor.name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(monitor.name): \(monitor.windows.isEmpty ? "keine Fenster" : monitor.windows.map(\.app).joined(separator: ", "))")
        .accessibilityIdentifier("monitor")
    }

    private var colors: [Color] {
        monitor.windows.isEmpty ? [.clear] : monitor.windows.map { AppTint.of($0.app) }
    }
}

private struct PCWindowView: View {
    let app: String

    private let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    var body: some View {
        let tint = AppTint.of(app)
        Text(app)
            .font(.caption.weight(.semibold))
            .multilineTextAlignment(.center)
            // A single word is never hyphenated.
            .lineLimit(app.contains(" ") ? 2 : 1)
            .minimumScaleFactor(0.6)
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [tint.opacity(0.42), tint.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
            // Whatever lies behind it stays behind it.
            .background(Color.blockBackground)
            .clipShape(shape)
            .overlay { shape.strokeBorder(tint.opacity(0.45), lineWidth: 0.75) }
            // Drawn at a fixed size, so larger text would only cover the picture.
            .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// The same colour for the same program, everywhere and always.
private enum AppTint {
    static func of(_ app: String) -> Color {
        let name = app.lowercased()
        func isOne(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if isOne("chrome", "edge", "firefox", "browser", "brave", "opera") { return .indigo }
        if isOne("code", "studio", "intellij", "rider", "cursor") { return .blue }
        if isOne("terminal", "powershell", "eingabeaufforderung") { return .orange }
        if isOne("word", "excel", "notiz", "editor", "acrobat", "onenote", "powerpoint", "obsidian") { return .teal }
        let others: [Color] = [.purple, .mint, .pink, .cyan, .brown]
        // Not `hashValue`: that one differs with every launch.
        return others[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % others.count]
    }
}

extension PCStore.Status {
    var title: String {
        switch self {
        case .ready: "Bereit"
        case .locked: "Gesperrt"
        case .offline: "Offline"
        case .unknown: "Status unbekannt"
        }
    }

    var tint: Color {
        switch self {
        case .ready: .green
        case .locked: .orange
        case .offline: .red
        case .unknown: .secondary.opacity(0.5)
        }
    }
}

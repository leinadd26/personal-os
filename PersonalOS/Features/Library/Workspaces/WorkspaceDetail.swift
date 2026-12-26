import SwiftUI

/// Name and PC, the monitors with their windows, and what opens on start. The arrangement itself
/// is made on the PC later.
struct WorkspaceDetail<Actions: View>: View {
    let entry: LibraryWorkspace
    let usedIn: [String]
    let isUpright: Bool
    @ViewBuilder let actions: Actions

    private var setup: WorkspaceSetup { entry.setup }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isUpright ? 32 : 28) {
                VStack(alignment: .leading, spacing: 4) {
                    PlanHeader(title: entry.workspace.name, isUpright: isUpright) {
                        ComputerStatusLabel(name: setup.computer)
                        MoreMenu { actions }
                    }
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                monitors
                startItems
                if !usedIn.isEmpty { usage }
            }
            // Room for the monitors' glow, which the scroll view would cut off.
            .padding(.horizontal, glowRoom)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -glowRoom)
    }

    private let glowRoom: CGFloat = 24

    private var summary: String {
        let monitors = setup.monitors.count, windows = setup.windowCount
        return "\(monitors) \(monitors == 1 ? "Monitor" : "Monitore") · \(windows) Fenster"
    }

    private var monitors: some View {
        HStack(alignment: .top, spacing: isUpright ? 20 : 28) {
            ForEach(setup.monitors) { MonitorView(monitor: $0) }
        }
        .frame(maxWidth: setup.monitors.count == 1 ? 400 : .infinity)
        .frame(maxWidth: .infinity)
    }

    private var startItems: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Beim Start")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(setup.startItems) { item in
                    if item.id != setup.startItems.first?.id {
                        Divider().padding(.leading, 68)
                    }
                    StartItemRow(item: item)
                }
            }
            .background(Color.blockBackground, in: .rect(cornerRadius: Metrics.blockCornerRadius, style: .continuous))
        }
    }

    private var usage: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Verwendet in")
                .foregroundStyle(.secondary)
            Text(usedIn.joined(separator: " · "))
                .fontWeight(.medium)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("used-in")
    }
}

/// The PC's name and whether it can be reached.
private struct ComputerStatusLabel: View {
    let name: String

    @Environment(\.computerStatus) private var status

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(status.tint)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).fontWeight(.medium)
                Text(status.title).foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("computer-status")
    }
}

private extension ComputerStatus {
    var title: String {
        switch self {
        case .unknown: "Status unbekannt"
        case .online: "Online"
        case .offline: "Offline"
        }
    }

    var tint: Color {
        switch self {
        case .unknown: .secondary.opacity(0.5)
        case .online: .green
        case .offline: .red
        }
    }
}

/// One monitor, softly lit by its windows.
private struct MonitorView: View {
    let monitor: WorkspaceMonitor

    private let screen = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { area in
                ZStack(alignment: .topLeading) {
                    ForEach(monitor.windows) { window in
                        WindowView(window: window)
                            .padding(2)
                            .frame(width: area.size.width * window.width, height: area.size.height * window.height)
                            .offset(x: area.size.width * window.x, y: area.size.height * window.y)
                    }
                }
            }
            .padding(4)
            .aspectRatio(16 / 10, contentMode: .fit)
            .background(Color.blockBackground, in: screen)
            .overlay { screen.strokeBorder(.primary.opacity(0.28), lineWidth: 1) }
            .background {
                screen
                    .fill(glow)
                    .blur(radius: 18)
                    .opacity(0.45)
                    .padding(-3)
            }

            Rectangle()
                .fill(.primary.opacity(0.22))
                .frame(width: 36, height: 14)
            Capsule()
                .fill(.primary.opacity(0.32))
                .frame(width: 100, height: 4)
            Text(monitor.name)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(monitor.name): \(monitor.windows.map(\.title).joined(separator: ", "))")
        .accessibilityIdentifier("monitor")
    }

    private var glow: LinearGradient {
        LinearGradient(colors: monitor.windows.map(\.content.tint), startPoint: .leading, endPoint: .trailing)
    }
}

private struct WindowView: View {
    let window: WorkspaceWindow

    private let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            window.content.tint.opacity(0.35)
                .frame(height: 14)
            Text(window.title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(LinearGradient(
            colors: [window.content.tint.opacity(0.3), window.content.tint.opacity(0.12)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        ))
        .clipShape(shape)
    }
}

/// Address or path appear only on request.
private struct StartItemRow: View {
    let item: StartItem

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.pageChange) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: item.content.symbol)
                        .font(.body.weight(.medium))
                        .foregroundStyle(item.content.tint)
                        .frame(width: 38, height: 38)
                        .background(item.content.tint.opacity(0.14), in: .rect(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.body.weight(.medium))
                        Text(item.app).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 64)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(isExpanded ? "Speicherort ausblenden" : "Speicherort einblenden")
            .accessibilityIdentifier("start-\(item.title)")

            if isExpanded {
                Text(item.location)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(.leading, 68)
                    .padding(.trailing, 16)
                    .padding(.bottom, 14)
                    .transition(.opacity)
                    .accessibilityIdentifier("start-location")
            }
        }
    }
}

private extension ContentKind {
    var symbol: String {
        switch self {
        case .web: "globe"
        case .project: "folder"
        case .document: "doc.text"
        case .terminal: "terminal"
        }
    }

    var tint: Color {
        switch self {
        case .web: .indigo
        case .project: .blue
        case .document: .teal
        case .terminal: .orange
        }
    }
}

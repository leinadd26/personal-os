import SwiftUI

/// Name and PC, and the arrangement as it is really saved there. Only to look at: the iPad starts nothing.
struct WorkspaceDetail<Actions: View>: View {
    let entry: LibraryWorkspace
    let usedIn: [String]
    let isUpright: Bool
    @ViewBuilder let actions: Actions

    @Environment(PCStore.self) private var pcs: PCStore?

    var body: some View {
        let place = pcs?.place(of: entry.id)
        ScrollView {
            VStack(alignment: .leading, spacing: isUpright ? 32 : 28) {
                VStack(alignment: .leading, spacing: 4) {
                    PlanHeader(title: entry.workspace.name, isUpright: isUpright) {
                        if let pcs, let place { ComputerStatusLabel(name: place.pc.name, status: pcs.status(of: place.pc)) }
                        MoreMenu { actions }
                    }
                    if let pcs, let place {
                        Text(summary(pcs, place.pc, place.preview))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("workspace-summary")
                    }
                }
                if let place {
                    PCLayoutView(layout: place.preview.layout, spacing: isUpright ? 20 : 28, isLit: true)
                } else {
                    empty
                }
                if !usedIn.isEmpty { usage }
            }
            // Room for the monitors' glow, which the scroll view would cut off.
            .padding(.horizontal, glowRoom)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -glowRoom)
    }

    private let glowRoom: CGFloat = 44

    private func summary(_ pcs: PCStore, _ pc: PC, _ preview: PCPreview) -> String {
        let state: String? = switch pcs.status(of: pc) {
        case .offline, .unknown: "Zuletzt gespeicherte Anordnung"
        case .ready, .locked: pcs.active(on: pc) == entry.id ? "Aktiv am PC" : nil
        }
        return [preview.layout.summary, state].compactMap(\.self).joined(separator: " · ")
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Noch keine Anordnung", systemImage: "display")
        } description: {
            Text(explanation)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .background(Color.blockBackground, in: .rect(cornerRadius: Metrics.blockCornerRadius, style: .continuous))
        .accessibilityIdentifier("workspace-empty")
    }

    private var explanation: String {
        guard let pcs, pcs.isSignedIn else { return "Melde dich in den Einstellungen an, um Anordnungen von deinem PC zu sehen." }
        if pcs.isMissing { return "In deiner Datenbank fehlt noch die Erweiterung für PCs." }
        if !pcs.hasRead { return "Gerade keine Verbindung zu deinem Konto." }
        if pcs.pcs.isEmpty { return "Noch kein PC verbunden. Öffne Personal OS auf deinem PC und wähle „PC verbinden“." }
        return "Speichere sie auf deinem PC mit Personal OS. Sie erscheint dann hier."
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
    let status: PCStore.Status

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(status.tint)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).fontWeight(.medium)
                Text(status.title)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("computer-status")
    }
}

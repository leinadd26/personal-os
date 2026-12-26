import SwiftUI

struct DayHeader: View {
    let store: DayStore
    let isUnsaved: Bool
    let isCompact: Bool
    let onBack: (() -> Void)?
    let onChooseTemplate: (DayTemplate) -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            if let onBack {
                Button("Zurück zum Kalender", systemImage: "chevron.left", action: onBack)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .accessibilityIdentifier("back-to-calendar")
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text(store.day.title)
                        .foregroundStyle(.secondary)
                    if isUnsaved {
                        Label("Nicht gespeichert", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                Text("Dein Tag")
                    .font(.largeTitle.bold())
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if store.isReadOnly {
                pastStatus
            } else {
                if store.isPlanning {
                    templateMenu
                        .transition(.opacity.combined(with: .scale(0.92)))
                }
                PlanModeButton(isPlanning: store.isPlanning) {
                    withAnimation(.planTransition) { store.toggleMode() }
                }
            }
        }
    }

    private var templateMenu: some View {
        Menu {
            Section("Vorlage übernehmen") {
                ForEach(SampleCatalog.templates) { template in
                    Button(template.name, systemImage: template.symbol) { onChooseTemplate(template) }
                }
            }
        } label: {
            if isCompact {
                Label("Vorlagen", systemImage: "square.on.square").labelStyle(.iconOnly)
            } else {
                Label("Vorlagen", systemImage: "square.on.square")
            }
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .controlSize(.large)
        .accessibilityIdentifier("templates")
    }

    /// Past days show how far planning came, never whether anything was done.
    @ViewBuilder
    private var pastStatus: some View {
        if store.status == .planned || !store.plan.isUntouched {
            Label(store.status.title, systemImage: store.status.symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(height: 48)
                .accessibilityIdentifier("past-status")
        }
    }
}

extension PlanStatus {
    var title: String {
        switch self {
        case .draft: "Entwurf"
        case .planned: "Geplant"
        }
    }

    var symbol: String {
        switch self {
        case .draft: "pencil"
        case .planned: "checkmark.circle.fill"
        }
    }
}

/// "Finish planning" turns into "Edit plan". It stays the same button throughout,
/// so its glass, tint and width morph instead of being swapped.
struct PlanModeButton: View {
    let isPlanning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isPlanning ? "checkmark" : "pencil")
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(isPlanning ? Color.white : Color.primary)
                // One title leaves before the other arrives, so they never overlap.
                ZStack(alignment: .leading) {
                    if isPlanning {
                        Text("Finish planning").foregroundStyle(.white).transition(.titleSwap)
                    } else {
                        Text("Edit plan").foregroundStyle(.primary).transition(.titleSwap)
                    }
                }
                .fixedSize()
            }
            .font(.body.weight(.semibold))
            .padding(.horizontal, 20)
            // As high as the system's large buttons beside it.
            .frame(height: 50)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(
            .regular.tint(isPlanning ? Color.accentColor : nil).interactive(),
            in: .capsule
        )
        .accessibilityIdentifier("plan-mode")
    }
}

private extension AnyTransition {
    static var titleSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.16)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
}

#Preview("Header – antippen zum Wechseln") {
    DayHeader(store: DayStore(), isUnsaved: false, isCompact: false, onBack: {}, onChooseTemplate: { _ in })
        .padding(40)
        .background(Color.pageBackground)
}

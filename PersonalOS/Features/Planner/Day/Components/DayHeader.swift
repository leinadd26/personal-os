import SwiftUI

/// Title on the left, actions on the right. The way back stands beside the title.
struct PlanHeader<Actions: View>: View {
    let title: String
    var isUnsaved = false
    var isUpright = false
    var back: HeaderBack?
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            if let back {
                Button(back.title, systemImage: "chevron.left", action: back.action)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .accessibilityIdentifier(back.identifier)
                    .transition(.opacity.combined(with: .scale(0.8)))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    // Upright there is less room beside the buttons, and dates are long.
                    .font(isUpright ? .title.bold() : .largeTitle.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("page-title")
                if isUnsaved { UnsavedLabel() }
            }
            Spacer(minLength: 0)
            actions
        }
        .frame(minHeight: 50)
    }
}

struct HeaderBack {
    let title: String
    let identifier: String
    let action: () -> Void
}

struct UnsavedLabel: View {
    var body: some View {
        Label("Nicht gespeichert", systemImage: "exclamationmark.triangle")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.orange)
            .lineLimit(1)
    }
}

struct DayHeader: View {
    let store: DayStore
    let isUnsaved: Bool
    let isUpright: Bool
    let onBack: (() -> Void)?
    let onChooseTemplate: (DayTemplate) -> Void
    let onSaveAsTemplate: () -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        PlanHeader(
            title: store.day.title,
            isUnsaved: isUnsaved,
            isUpright: isUpright,
            back: onBack.map { HeaderBack(title: "Zurück zum Kalender", identifier: "back-to-calendar", action: $0) }
        ) {
            if store.isReadOnly {
                pastStatus
            } else {
                if store.isPlanning {
                    templateMenu
                        .transition(.opacity.combined(with: .scale(0.92)))
                } else {
                    moreMenu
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
            let templates = library.templates()
            if !templates.isEmpty {
                Section("Vorlage übernehmen") {
                    ForEach(templates) { template in
                        Button(template.name) { onChooseTemplate(template) }
                    }
                }
            }
            Section { saveButton }
        } label: {
            if horizontalSizeClass == .compact {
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

    /// A finished or past day can still become a template.
    private var moreMenu: some View {
        MoreMenu { saveButton }
    }

    private var saveButton: some View {
        Button("Als Vorlage speichern …", systemImage: "square.and.arrow.down", action: onSaveAsTemplate)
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
            moreMenu
        }
    }
}

/// Secondary actions behind a quiet round button.
struct MoreMenu<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            Label("Weitere Aktionen", systemImage: "ellipsis").labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityIdentifier("more")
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
    var finishTitle = "Finish planning"
    var editTitle = "Edit plan"
    var identifier = "plan-mode"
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
                        Text(finishTitle).foregroundStyle(.white).transition(.titleSwap)
                    } else {
                        Text(editTitle).foregroundStyle(.primary).transition(.titleSwap)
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
        .accessibilityIdentifier(identifier)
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
    DayHeader(store: DayStore(), isUnsaved: false, isUpright: false, onBack: {}, onChooseTemplate: { _ in }, onSaveAsTemplate: {})
        .environment(LibraryStore())
        .padding(40)
        .background(Color.pageBackground)
}

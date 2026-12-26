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
                secondaryMenu
                PlanModeButton(isPlanning: store.isPlanning) {
                    withAnimation(.planTransition) { store.toggleMode() }
                }
            }
        }
    }

    /// "Vorlagen" while planning, a quiet "…" afterwards. One menu that changes its shape along with
    /// the button beside it, so there is never a second one fading out in between.
    private var secondaryMenu: some View {
        Morph(progress: store.isPlanning ? 1 : 0) { progress in
            Menu {
                if store.isPlanning { templateSection }
                Section { saveButton }
            } label: {
                // The system's glass adds 20 points at the sides and 15 above and below. So the dots
                // sit in a circle of 40, and "Vorlagen" is exactly as high as the button beside it.
                MorphingLabel(progress: progress, showsSecond: store.isPlanning, first: {
                    Image(systemName: "ellipsis")
                        .frame(width: 0, height: 10)
                }, second: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.on.square")
                        if horizontalSizeClass != .compact { Text("Vorlagen") }
                    }
                    .frame(height: 20)
                }, squeeze: 24)
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .accessibilityLabel(store.isPlanning ? "Vorlagen" : "Weitere Aktionen")
        .accessibilityIdentifier(store.isPlanning ? "templates" : "more")
    }

    @ViewBuilder
    private var templateSection: some View {
        let templates = library.templates()
        if !templates.isEmpty {
            Section("Vorlage übernehmen") {
                ForEach(templates) { template in
                    Button(template.name) { onChooseTemplate(template) }
                }
            }
        }
    }

    private var saveButton: some View {
        Button("Als Vorlage speichern", systemImage: "square.and.arrow.down", action: onSaveAsTemplate)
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
            // A past day can still become a template.
            MoreMenu { saveButton }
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

/// "Finish planning" turns into "Edit plan". It stays the same button throughout: width, title and
/// symbol follow one running value, and its right edge stays where it is.
struct PlanModeButton: View {
    let isPlanning: Bool
    var finishTitle = "Finish planning"
    var editTitle = "Edit plan"
    var identifier = "plan-mode"
    let action: () -> Void

    var body: some View {
        Morph(progress: isPlanning ? 1 : 0) { progress in
            Button(action: action) {
                MorphingLabel(progress: progress, showsSecond: isPlanning) {
                    label(editTitle, symbol: "pencil").foregroundStyle(Color.primary)
                } second: {
                    label(finishTitle, symbol: "checkmark").foregroundStyle(Color.white)
                }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(
                .regular.tint(isPlanning ? Color.accentColor : nil).interactive(),
                in: .capsule
            )
        }
        .accessibilityLabel(isPlanning ? finishTitle : editTitle)
        .accessibilityIdentifier(identifier)
    }

    private func label(_ title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
            Text(title)
        }
        .font(.body.weight(.semibold))
        .padding(.horizontal, 20)
        // As high as the system's large buttons beside it.
        .frame(height: 50)
    }
}

#Preview("Header – antippen zum Wechseln") {
    DayHeader(store: DayStore(), isUnsaved: false, isUpright: false, onBack: {}, onChooseTemplate: { _ in }, onSaveAsTemplate: {})
        .environment(LibraryStore())
        .padding(40)
        .background(Color.pageBackground)
}

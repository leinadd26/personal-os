import SwiftUI

struct TodayHeader: View {
    let date: Date
    let isPlanning: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text("Dein Tag")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            PlanModeButton(isPlanning: isPlanning, action: onToggle)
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
                Text(isPlanning ? "Finish planning" : "Edit plan")
                    .contentTransition(.interpolate)
                    .fixedSize()
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(isPlanning ? Color.white : Color.primary)
            .padding(.horizontal, 20)
            .frame(height: 48)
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

#Preview("Header – antippen zum Wechseln") {
    @Previewable @State var isPlanning = true

    TodayHeader(date: .now, isPlanning: isPlanning) {
        withAnimation(.planTransition) { isPlanning.toggle() }
    }
    .padding(40)
    .background(Color.pageBackground)
}

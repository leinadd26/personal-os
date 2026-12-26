import SwiftUI

/// An activity block. Always the same height, whatever its duration.
struct ActivityBlockView: View {
    @Binding var block: ActivityBlock
    let isEditing: Bool

    @ScaledMetric(relativeTo: .headline) private var height = Metrics.blockHeight

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: block.kind.symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(block.kind.tint)
                .frame(width: 44, height: 44)
                .background(block.kind.tint.opacity(0.14), in: .circle)
                .frame(width: Metrics.threadColumnWidth)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                titleRow
                if isEditing || hasDetails {
                    detailRow
                }
            }
            .padding(.trailing, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .background { background }
        .contentShape(shape)
        .contentShape(.dragPreview, shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(block.kind.title)
        .accessibilityIdentifier("block")
    }

    private var titleRow: some View {
        HStack(spacing: 14) {
            Text(block.kind.title)
                .font(.headline)

            Spacer(minLength: 8)

            if block.durationMinutes != nil {
                DurationControl(minutes: duration, isEditing: isEditing)
            }
            if isEditing {
                Image(systemName: "line.3.horizontal")
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                    .transition(.opacity.combined(with: .scale(0.8)))
            }
        }
        .frame(minHeight: 36)
    }

    private var detailRow: some View {
        HStack(spacing: 20) {
            OptionMenu(
                placeholder: "Aktivität",
                options: SampleCatalog.activities(for: block.kind),
                selection: $block.activity,
                isEditing: isEditing
            )
            OptionMenu(
                placeholder: "Workspace",
                options: SampleCatalog.workspaces,
                selection: $block.workspace,
                isEditing: isEditing
            )
        }
    }

    private var hasDetails: Bool {
        block.activity != nil || block.workspace != nil
    }

    private var duration: Binding<Int> {
        Binding(
            get: { block.durationMinutes ?? FocusPreset.default.minutes },
            set: { block.durationMinutes = $0 }
        )
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.blockCornerRadius, style: .continuous)
    }

    private var background: some View {
        shape.fill(Color.blockBackground)
    }
}

#Preview("Blöcke – Planning") {
    @Previewable @State var empty = ActivityBlock(kind: .productive)
    @Previewable @State var filled = ActivityBlock(
        kind: .productive,
        activity: SampleCatalog.productiveActivities[0],
        workspace: SampleCatalog.workspaces[0],
        durationMinutes: 90
    )
    @Previewable @State var sport = ActivityBlock(kind: .sport, activity: SampleCatalog.sportActivities[0])

    VStack(spacing: 16) {
        ActivityBlockView(block: $empty, isEditing: true)
        ActivityBlockView(block: $filled, isEditing: true)
        ActivityBlockView(block: $sport, isEditing: true)
    }
    .padding(40)
    .background(Color.pageBackground)
}

#Preview("Blöcke – Overview, Dark") {
    VStack(spacing: 16) {
        ActivityBlockView(block: .constant(ActivityBlock(kind: .productive)), isEditing: false)
        ActivityBlockView(
            block: .constant(ActivityBlock(
                kind: .sport,
                activity: SampleCatalog.sportActivities[1],
                workspace: SampleCatalog.workspaces[2]
            )),
            isEditing: false
        )
    }
    .padding(40)
    .background(Color.pageBackground)
    .preferredColorScheme(.dark)
}

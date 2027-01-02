import SwiftUI

/// An activity block. Always the same height, whatever its duration.
struct ActivityBlockView: View {
    @Binding var block: ActivityBlock
    let isEditing: Bool
    /// What the iPhone last reported about this block.
    var progress: DayRun.BlockProgress?
    /// When it is likely to take place, or did.
    var time: BlockTime?

    @Environment(LibraryStore.self) private var library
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
                if let time {
                    Text(time.text)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                        .frame(minHeight: 20)
                        .accessibilityLabel(time.spoken)
                        .accessibilityIdentifier("block-time")
                        .transition(.opacity)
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
                .lineLimit(1)

            if let progress {
                BlockProgressLabel(progress: progress, kind: block.kind)
                    // A long name gives way first.
                    .layoutPriority(1)
                    .transition(.opacity)
            }

            Spacer(minLength: 8)

            if block.durationMinutes != nil {
                DurationControl(minutes: duration, isEditing: isEditing, rowHeight: rowHeight)
            } else if isEditing || time?.isEstimate == true {
                BufferControl(minutes: buffer, isEditing: isEditing, rowHeight: rowHeight)
                    .transition(.opacity)
            }
            if isEditing {
                Image(systemName: "line.3.horizontal")
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                    .transition(.opacity.combined(with: .scale(0.8)))
            }
        }
        .frame(minHeight: rowHeight)
    }

    /// Two lines spread out, three move together. So a block keeps its height.
    private var rowHeight: CGFloat { time == nil ? 36 : 26 }

    private var detailRow: some View {
        HStack(spacing: 20) {
            OptionMenu(
                placeholder: "Aktivität",
                options: library.activities(block.kind),
                selection: activity,
                isEditing: isEditing,
                rowHeight: rowHeight
            )
            OptionMenu(
                placeholder: "Workspace",
                options: library.workspaces().map(\.workspace),
                selection: workspace,
                isEditing: isEditing,
                rowHeight: rowHeight
            )
        }
    }

    /// Under their present names. Archived ones stay visible, but only active ones can be chosen.
    private var activity: Binding<Activity?> {
        Binding(get: { block.activity.map { library.current($0) } }, set: { block.activity = $0 })
    }

    private var workspace: Binding<Workspace?> {
        Binding(get: { block.workspace.map { library.current($0) } }, set: { block.workspace = $0 })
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

    private var buffer: Binding<Int> {
        Binding(get: { block.forecastMinutes }, set: { block.bufferMinutes = $0 })
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.blockCornerRadius, style: .continuous)
    }

    private var background: some View {
        shape.fill(Color.blockBackground)
    }
}

/// The window below a block, in words for the eye and for the ear.
struct BlockTime: Equatable {
    let text: String
    let spoken: String
    let isEstimate: Bool
}

extension DayForecast {
    func time(of blockID: UUID) -> BlockTime? {
        blocks[blockID].map { BlockTime(text: text($0), spoken: spoken($0), isEstimate: !$0.isActual) }
    }
}

/// Points in time instead of a running timer: the iPad shows what it was told last.
private struct BlockProgressLabel: View {
    let progress: DayRun.BlockProgress
    let kind: BlockKind

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).imageScale(.small)
            Text(text).monospacedDigit()
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(isRunning ? AnyShapeStyle(kind.tint) : AnyShapeStyle(.secondary))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityIdentifier("block-progress")
    }

    private var isRunning: Bool {
        if case .running = progress { true } else { false }
    }

    private var symbol: String {
        switch progress {
        case .running: "play.fill"
        case .stopped: "pause.fill"
        case .ended: "checkmark"
        }
    }

    private var text: String {
        switch progress {
        case .running(let since): "Läuft seit \(RunReading.clock(since)) Uhr"
        case .stopped(let seconds): "Gestoppt bei \(RunReading.stopwatch(seconds))"
        case .ended(let seconds): "Beendet · \(RunReading.duration(seconds))"
        }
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
        ActivityBlockView(block: $filled, isEditing: true, time: BlockTime(text: "ca. 09:00 – 10:30", spoken: "", isEstimate: true))
        ActivityBlockView(block: $sport, isEditing: false, time: BlockTime(text: "ca. 23:00 – 01:00 (+1)", spoken: "", isEstimate: true))
    }
    .environment(LibraryStore())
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
    .environment(LibraryStore())
    .padding(40)
    .background(Color.pageBackground)
    .preferredColorScheme(.dark)
}

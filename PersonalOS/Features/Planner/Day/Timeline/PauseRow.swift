import SwiftUI

/// The automatic pause between two blocks: breathing room, a hairline and a small time label.
struct PauseRow: View {
    let minutes: Int
    let isEditing: Bool
    /// When the pause began, while the iPhone is in it.
    var since: Date?
    /// Changes whenever a drag tried to squeeze this pause away.
    let resistance: Int
    var isHidden = false
    let onChange: @MainActor (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            line
            timeLabel
            line
        }
        .padding(.horizontal, Metrics.threadColumnWidth / 2)
        .frame(height: Metrics.pauseHeight)
        .keyframeAnimator(initialValue: 1.0, trigger: resistance) { [reduceMotion] content, squeeze in
            content.scaleEffect(x: 1, y: reduceMotion ? 1 : squeeze)
        } keyframes: { _ in
            // Waits until the dropped block has landed.
            LinearKeyframe(1.0, duration: 0.2)
            // Compressed for a moment, then it springs back open.
            CubicKeyframe(0.45, duration: 0.12)
            SpringKeyframe(1.0, duration: 0.6, spring: Spring(duration: 0.35, bounce: 0.55))
        }
        .opacity(isHidden ? 0 : 1)
        .animation(isHidden ? .easeOut(duration: 0.15) : .easeIn(duration: 0.2), value: isHidden)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: resistance)
    }

    private var line: some View {
        Capsule()
            .fill(.quaternary)
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private var timeLabel: some View {
        Text("\(minutes) min" + (since.map { " · seit \(RunReading.clock($0))" } ?? ""))
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Color.chosenValue)
            .fixedSize()
            .accessibilityHidden(isEditing)
            .accessibilityLabel("Pause, \(minutes) Minuten")
            .accessibilityIdentifier("pause")
            .overlay {
                if isEditing {
                    menu
                        .padding(.horizontal, -12)
                        .frame(height: Metrics.pauseHeight)
                }
            }
    }

    private var menu: some View {
        Menu {
            Picker("Pausendauer", selection: Binding(get: { minutes }, set: { onChange($0) })) {
                ForEach(PauseLength.options, id: \.self) { option in
                    Text("\(option) Minuten").tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pause")
        .accessibilityValue("\(minutes) Minuten")
        .accessibilityIdentifier("pause")
    }
}

#Preview("Pause – antippen für Widerstand") {
    @Previewable @State var minutes = PauseLength.default
    @Previewable @State var resistance = 0

    VStack(spacing: 40) {
        PauseRow(minutes: minutes, isEditing: true, resistance: resistance) { minutes = $0 }
        Button("Zusammenschieben simulieren") { resistance += 1 }
    }
    .padding(40)
}

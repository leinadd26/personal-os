import SwiftUI

/// Quiet minute label. Tapping opens the focus presets.
struct DurationControl: View {
    @Binding var minutes: Int
    let isEditing: Bool

    var body: some View {
        if isEditing {
            Menu {
                ForEach(FocusPreset.allCases) { preset in
                    Toggle(isOn: isSelected(preset)) {
                        Text("\(preset.minutes) Minuten")
                        Text(preset.title)
                    }
                }
            } label: {
                label.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dauer")
            .accessibilityValue("\(minutes) Minuten")
            .transition(.opacity)
        } else {
            label.transition(.opacity)
        }
    }

    private var label: some View {
        Text("\(minutes) min")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(minWidth: 44, minHeight: 36, alignment: .trailing)
    }

    private func isSelected(_ preset: FocusPreset) -> Binding<Bool> {
        Binding(
            get: { minutes == preset.minutes },
            set: { _ in minutes = preset.minutes }
        )
    }
}

#Preview("Dauer") {
    @Previewable @State var minutes = FocusPreset.default.minutes

    VStack(spacing: 24) {
        DurationControl(minutes: $minutes, isEditing: true)
        DurationControl(minutes: $minutes, isEditing: false)
    }
    .padding(40)
}

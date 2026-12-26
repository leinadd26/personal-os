import SwiftUI

/// Quiet minute label. Tapping opens the focus presets.
struct DurationControl: View {
    @Binding var minutes: Int
    let isEditing: Bool

    var body: some View {
        // The same label in both states, so it glides instead of being swapped for a copy.
        Text("\(minutes) min")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.chosenValue)
            .frame(minWidth: 44, minHeight: 36, alignment: .trailing)
            .accessibilityHidden(isEditing)
            .overlay {
                if isEditing { menu }
            }
    }

    private var menu: some View {
        Menu {
            ForEach(FocusPreset.allCases) { preset in
                Toggle(isOn: isSelected(preset)) {
                    Text("\(preset.minutes) Minuten")
                    Text(preset.title)
                }
            }
        } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dauer")
        .accessibilityValue("\(minutes) Minuten")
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

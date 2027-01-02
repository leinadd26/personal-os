import SwiftUI

/// Quiet minute label. Tapping opens the focus presets.
struct DurationControl: View {
    @Binding var minutes: Int
    let isEditing: Bool
    var rowHeight: CGFloat = 36

    var body: some View {
        // The same label in both states, so it glides instead of being swapped for a copy.
        Text("\(minutes) min")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.chosenValue)
            .contentTransition(.numericText(value: Double(minutes)))
            .frame(minWidth: 44, minHeight: rowHeight, alignment: .trailing)
            .accessibilityHidden(isEditing)
            .overlay {
                if isEditing { menu.padding(.vertical, (rowHeight - 36) / 2) }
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

/// How much time the plan keeps free for sport. Looks like a duration, but measures nothing.
struct BufferControl: View {
    @Binding var minutes: Int
    let isEditing: Bool
    var rowHeight: CGFloat = 36

    var body: some View {
        Text("\(DayForecast.duration(minutes)) Puffer")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.chosenValue)
            .lineLimit(1)
            .contentTransition(.numericText(value: Double(minutes)))
            .frame(minWidth: 44, minHeight: rowHeight, alignment: .trailing)
            .accessibilityHidden(isEditing)
            .overlay {
                if isEditing { menu.padding(.vertical, (rowHeight - 36) / 2) }
            }
    }

    private var menu: some View {
        Menu {
            Section("Für die Planung freihalten") {
                Picker("Sportpuffer", selection: $minutes) {
                    ForEach(SportBuffer.options, id: \.self) { Text(DayForecast.duration($0)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sportpuffer")
        .accessibilityValue(DayForecast.duration(minutes))
    }
}

#Preview("Dauer") {
    @Previewable @State var minutes = FocusPreset.default.minutes
    @Previewable @State var buffer = SportBuffer.default

    VStack(spacing: 24) {
        DurationControl(minutes: $minutes, isEditing: true)
        DurationControl(minutes: $minutes, isEditing: false)
        BufferControl(minutes: $buffer, isEditing: true)
    }
    .padding(40)
}

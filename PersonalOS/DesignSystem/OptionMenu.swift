import SwiftUI

/// Anything that can be offered in an `OptionMenu`.
protocol MenuOption: Identifiable, Hashable {
    var name: String { get }
    var symbol: String { get }
}

extension Activity: MenuOption {}
extension Workspace: MenuOption {}

/// A compact, optional selection backed by a native menu.
/// While not editing it collapses to plain text, or to nothing if no value was chosen.
struct OptionMenu<Option: MenuOption>: View {
    let placeholder: String
    let options: [Option]
    @Binding var selection: Option?
    let isEditing: Bool

    var body: some View {
        if isEditing {
            Menu {
                Picker(placeholder, selection: $selection) {
                    ForEach(options) { option in
                        Label(option.name, systemImage: option.symbol)
                            .tag(Optional(option))
                    }
                }
                .pickerStyle(.inline)

                if selection != nil {
                    Button("Auswahl entfernen", systemImage: "xmark") {
                        selection = nil
                    }
                }
            } label: {
                OptionLabel(
                    title: selection?.name ?? placeholder,
                    isPlaceholder: selection == nil,
                    showsChevron: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(placeholder)
            .accessibilityValue(selection?.name ?? "Nicht ausgewählt")
            .transition(.opacity)
        } else if let selection {
            OptionLabel(title: selection.name, isPlaceholder: false, showsChevron: false)
                .transition(.opacity)
        }
    }
}

private struct OptionLabel: View {
    let title: String
    let isPlaceholder: Bool
    let showsChevron: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.subheadline)
        .foregroundStyle(isPlaceholder ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
        // Generous hit area for finger and Pencil without adding visual weight.
        .frame(minHeight: 36)
        .contentShape(.rect)
    }
}

#Preview("Auswahlmenüs") {
    @Previewable @State var activity: Activity? = SampleCatalog.productiveActivities[0]
    @Previewable @State var workspace: Workspace?

    VStack(alignment: .leading, spacing: 24) {
        ForEach([true, false], id: \.self) { isEditing in
            HStack(spacing: 20) {
                OptionMenu(placeholder: "Aktivität", options: SampleCatalog.productiveActivities, selection: $activity, isEditing: isEditing)
                OptionMenu(placeholder: "Workspace", options: SampleCatalog.workspaces, selection: $workspace, isEditing: isEditing)
            }
        }
    }
    .padding(40)
}

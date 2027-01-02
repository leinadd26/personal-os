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
    /// Less where three lines share a block. The area to touch stays the same.
    var rowHeight: CGFloat = 36

    var body: some View {
        if isEditing || selection != nil {
            // The same label in both states, so it glides instead of being swapped for a copy.
            OptionLabel(
                title: selection?.name ?? placeholder,
                isPlaceholder: selection == nil,
                showsChevron: isEditing,
                height: rowHeight
            )
            .accessibilityHidden(isEditing)
            .overlay {
                if isEditing { menu.padding(.vertical, (rowHeight - 36) / 2) }
            }
            .transition(.opacity)
        }
    }

    private var menu: some View {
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
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(placeholder)
        .accessibilityValue(selection?.name ?? "Nicht ausgewählt")
    }
}

private struct OptionLabel: View {
    let title: String
    let isPlaceholder: Bool
    let showsChevron: Bool
    let height: CGFloat

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .transition(.opacity)
            }
        }
        .font(.subheadline)
        .foregroundStyle(isPlaceholder ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.chosenValue))
        // Generous hit area for finger and Pencil without adding visual weight.
        .frame(minHeight: height)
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

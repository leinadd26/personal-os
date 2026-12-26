import SwiftUI

/// The second level of navigation: quiet text buttons, clearly below the app's own tabs.
/// Planner and library share it, so it stands in exactly the same place on every page.
struct SectionNavigation<Item: Identifiable & Hashable, Accessory: View>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    let identifier: (Item) -> String
    let onSelect: (Item) -> Void
    @ViewBuilder let accessory: Accessory

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                // Only the selection has a surface.
                let isSelected = item == selection
                Button { onSelect(item) } label: {
                    Text(title(item))
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(.fill.tertiary.opacity(isSelected ? 1 : 0), in: .capsule)
                        .frame(height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(identifier(item))
            }
            Spacer(minLength: 0)
            accessory
        }
        .frame(height: 44)
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: horizontalSizeClass == .compact))
        // Above the area with which a plan hides blocks that scroll out at the top.
        .zIndex(1)
    }
}

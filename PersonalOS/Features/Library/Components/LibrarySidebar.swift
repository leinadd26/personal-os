import SwiftUI

struct SidebarEntry: Identifiable, Hashable {
    let id: String
    let title: String
    var subtitle: String?
    let symbol: String
}

/// The list on the left. The selection has a surface; swiping left archives.
struct LibrarySidebar<Actions: View, Footer: View>: View {
    let entries: [SidebarEntry]
    let selection: String?
    let onSelect: (String) -> Void
    let onArchive: (String) -> Void
    /// Also offered on holding a row.
    @ViewBuilder let actions: (String) -> Actions
    @ViewBuilder let footer: Footer

    var body: some View {
        List {
            Group {
                ForEach(entries) { entry in
                    row(entry)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button("Archivieren", systemImage: "archivebox") {
                                withAnimation(.planEdit) { onArchive(entry.id) }
                            }
                            .tint(.orange)
                        }
                        .contextMenu { actions(entry.id) }
                }
                footer
            }
            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, 40, for: .scrollContent)
        .accessibilityIdentifier("library-list")
    }

    private func row(_ entry: SidebarEntry) -> some View {
        let isSelected = entry.id == selection
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button { onSelect(entry.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.symbol)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .lineLimit(2)
                    if let subtitle = entry.subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .background(Color.blockBackground.opacity(isSelected ? 1 : 0), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, shape)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("entry-\(entry.title)")
    }
}

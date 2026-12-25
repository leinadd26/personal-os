import SwiftUI

/// The sequential day. Built on `List` so that swiping, reordering and dropping are the system's own.
struct DayTimelineView: View {
    let store: TodayStore
    @State private var dragState = TimelineDragState()

    var body: some View {
        List {
            Section {
                rows
            }
            // The list draws its closing line while something is dragged over it, even though it is hidden.
            .listSectionSeparator(.hidden)
            .listSectionSeparatorTint(.clear)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .accessibilityIdentifier("timeline")
    }

    private var rows: some View {
        ForEach(store.rows) { row in
            content(for: row)
                // TodayView covers what would otherwise scroll into the header.
                .background { ListClipDisabler(dragState: dragState, allowsSwipes: store.isPlanning) }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowSeparatorTint(.clear)
                .listRowBackground(Color.clear)
                // Pauses and slots too: next to rows that cannot move, the system refuses many drops.
                // Moving one of them changes nothing, it springs back.
                .moveDisabled(!store.isPlanning)
        }
        .onMove { source, destination in
            withAnimation(.planEdit) {
                store.moveRows(from: source, to: destination)
            }
        }
        .dropDestination(for: PaletteTool.self) { tools, offset in
            withAnimation(.planEdit) {
                store.insert(tools, atRow: offset)
            }
        }
    }

    @ViewBuilder
    private func content(for row: TimelineRow) -> some View {
        switch row {
        case .anchor(let anchor, let isFirst, let isLast):
            AnchorRow(anchor: anchor, isFirst: isFirst, isLast: isLast, isEditing: store.isPlanning) { name in
                store.rename(anchor, to: name)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if store.isPlanning { deleteButton(for: anchor.id) }
            }

        case .block(let block):
            ActivityBlockView(block: binding(for: block), isEditing: store.isPlanning)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if store.isPlanning { deleteButton(for: block.id) }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    if store.isPlanning { duplicateButton(for: block) }
                }

        case .pause(let blockID, let minutes):
            PauseRow(
                minutes: minutes,
                isEditing: store.isPlanning,
                resistance: store.pauseResistance[blockID, default: 0],
                isHidden: dragState.isReordering
            ) { minutes in
                store.setPause(after: blockID, minutes: minutes)
            }

        case .slot(_, let isLast):
            DropSlotRow(isLast: isLast)
        }
    }

    private func deleteButton(for id: UUID) -> some View {
        Button("Löschen", systemImage: "trash", role: .destructive) {
            withAnimation(.planEdit) { store.remove(id) }
        }
    }

    private func duplicateButton(for block: ActivityBlock) -> some View {
        Button("Duplizieren", systemImage: "plus.square.on.square") {
            withAnimation(.planEdit) { store.duplicate(block) }
        }
        .tint(.blue)
    }

    private func binding(for block: ActivityBlock) -> Binding<ActivityBlock> {
        Binding(get: { block }, set: { store.update($0) })
    }
}

#Preview("Timeline – gefüllt") {
    DayTimelineView(store: TodayStore(plan: .sample()))
        .padding(40)
        .background(Color.pageBackground)
}

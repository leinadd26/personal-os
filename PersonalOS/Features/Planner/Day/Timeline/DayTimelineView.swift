import SwiftUI

/// The sequential day. Built on `List` so that swiping, reordering and dropping are the system's own.
struct DayTimelineView: View {
    let store: DayStore
    @State private var dragState = TimelineDragState()
    /// Counts the minutes that have passed while the day is being carried out.
    @State private var minute = 0

    var body: some View {
        ScrollViewReader { proxy in
            list
                // The name being typed stays above the keyboard, even in the last row.
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    guard let renaming = store.renaming else { return }
                    withAnimation { proxy.scrollTo(renaming.anchorID.uuidString) }
                }
        }
    }

    private var list: some View {
        List {
            Section {
                rows
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .accessibilityIdentifier("timeline")
        // Only the display moves on. Nothing is saved or sent for that.
        .task(id: store.forecastFollowsClock) {
            while store.forecastFollowsClock, !Task.isCancelled {
                let second = store.clock().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(60.05 - second))
                guard !Task.isCancelled else { return }
                withAnimation(.planEdit) { minute += 1 }
            }
        }
    }

    private var forecast: DayForecast {
        _ = minute
        return store.forecast
    }

    private var rows: some View {
        let forecast = self.forecast
        return ForEach(store.rows) { row in
            content(for: row, forecast)
                // DayView covers what would otherwise scroll into the header.
                .background { ListClipDisabler(dragState: dragState, allowsSwipes: store.isPlanning) }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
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
    private func content(for row: TimelineRow, _ forecast: DayForecast) -> some View {
        switch row {
        case .anchor(let anchor, let isFirst, let isLast):
            AnchorRow(
                anchor: anchor,
                isFirst: isFirst,
                isLast: isLast,
                isEditing: store.isPlanning,
                forecast: forecast,
                hidesHint: dragState.isReordering,
                draft: draft(for: anchor),
                onStartRenaming: { store.startRenaming(anchor) },
                onCommit: { store.commitRenaming(of: anchor.id) },
                onChooseSymbol: { store.setSymbol($0, for: anchor.id) },
                onChooseStart: { start in withAnimation(.planEdit) { store.setStart(start, for: anchor.id) } }
            )
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                if store.isPlanning { deleteButton(for: anchor.id) }
            }

        case .block(let block):
            ActivityBlockView(block: binding(for: block), isEditing: store.isPlanning, progress: store.run?.progress(of: block.id), time: forecast.time(of: block.id))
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
                since: store.run?.pauseStart(after: blockID),
                resistance: store.pauseResistance[blockID, default: 0],
                isHidden: dragState.isReordering
            ) { minutes in
                withAnimation(.planEdit) { store.setPause(after: blockID, minutes: minutes) }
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

    private func draft(for anchor: Anchor) -> Binding<String>? {
        guard let renaming = store.renaming, renaming.anchorID == anchor.id else { return nil }
        return Binding(get: { store.renaming?.text ?? renaming.text }, set: { store.typeName($0) })
    }

    private func binding(for block: ActivityBlock) -> Binding<ActivityBlock> {
        Binding(get: { block }, set: { block in withAnimation(.planEdit) { store.update(block) } })
    }
}

#Preview("Timeline – mit Zeiten") {
    DayTimelineView(store: DayStore(plan: .timed()))
        .environment(LibraryStore())
        .padding(40)
        .background(Color.pageBackground)
}

#Preview("Timeline – gefüllt") {
    DayTimelineView(store: DayStore(plan: .sample()))
        .environment(LibraryStore())
        .padding(40)
        .background(Color.pageBackground)
}

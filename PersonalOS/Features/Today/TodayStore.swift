import SwiftUI

enum PlanMode: Hashable, Sendable {
    case planning
    case overview
}

/// Holds today's plan and every interaction the Today page offers.
/// Local only: sync will later attach here without touching the views.
@MainActor
@Observable
final class TodayStore {
    struct Removal: Identifiable {
        let id = UUID()
        let item: PlanItem
        let previousID: UUID?
        let index: Int
    }

    private(set) var plan: DayPlan
    private(set) var mode: PlanMode
    /// The most recent deletion, while it can still be undone.
    private(set) var lastRemoval: Removal?
    /// Counts up whenever someone tries to squeeze a pause away. Keyed by the block before the pause.
    private(set) var pauseResistance: [UUID: Int] = [:]

    init(plan: DayPlan = .newDay(), mode: PlanMode = .planning) {
        self.plan = plan
        self.mode = mode
    }

    var isPlanning: Bool { mode == .planning }
    var rows: [TimelineRow] { plan.rows(showsSlots: isPlanning) }

    // MARK: Mode

    func toggleMode() {
        mode = isPlanning ? .overview : .planning
        lastRemoval = nil
    }

    func startNewDayIfNeeded(now: Date = .now, calendar: Calendar = .current) {
        guard !calendar.isDate(plan.date, inSameDayAs: now) else { return }
        plan = .newDay(now)
        mode = .planning
        lastRemoval = nil
        pauseResistance = [:]
    }

    // MARK: Editing

    /// Inserts dropped tools. `rowOffset` counts displayed rows, including pauses and slots.
    func insert(_ tools: [PaletteTool], atRow rowOffset: Int) {
        guard isPlanning else { return }
        var index = rows.prefix(rowOffset).count { $0.itemID != nil }
        for tool in tools {
            plan.insert(tool.makeItem(), at: index)
            index += 1
        }
    }

    func append(_ tool: PaletteTool) {
        insert([tool], atRow: rows.count)
    }

    func moveRows(from source: IndexSet, to destination: Int) {
        guard isPlanning, let origin = source.first else { return }
        let before = rows
        var after = before
        after.move(fromOffsets: source, toOffset: destination)

        let oldOrder = plan.items.map(\.id)
        let newOrder = after.compactMap(\.itemID)

        guard newOrder != oldOrder else {
            // The block only crossed a pause: nothing moves, the pause pushes back.
            let crossed = before[min(origin, destination)..<max(origin, min(destination, before.count))]
            for case .pause(let blockID, _) in crossed {
                pauseResistance[blockID, default: 0] += 1
            }
            return
        }
        plan.reorder(to: newOrder)
    }

    func update(_ block: ActivityBlock) {
        guard isPlanning else { return }
        plan.update(block)
    }

    func setPause(after blockID: UUID, minutes: Int) {
        guard isPlanning, let index = plan.index(of: blockID),
              var block = plan.items[index].block else { return }
        block.pauseAfterMinutes = minutes
        plan.update(block)
    }

    /// Also accepted right after planning ended: finishing the plan is what completes a name still being typed.
    func rename(_ anchor: Anchor, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != anchor.name else { return }
        var renamed = anchor
        renamed.name = name
        plan.update(renamed)
    }

    func duplicate(_ block: ActivityBlock) {
        guard isPlanning, let index = plan.index(of: block.id) else { return }
        plan.insert(.block(block.duplicated()), at: index + 1)
    }

    func remove(_ id: UUID) {
        guard isPlanning, let index = plan.index(of: id) else { return }
        let previousID = index > 0 ? plan.items[index - 1].id : nil
        guard let item = plan.remove(id) else { return }
        lastRemoval = Removal(item: item, previousID: previousID, index: index)
    }

    func undoRemoval() {
        guard isPlanning, let removal = lastRemoval else { return }
        plan.insert(removal.item, after: removal.previousID, fallbackIndex: removal.index)
        lastRemoval = nil
    }

    func dismissUndo(_ id: Removal.ID) {
        guard lastRemoval?.id == id else { return }
        lastRemoval = nil
    }
}

import SwiftUI

enum PlanMode: Hashable, Sendable {
    case planning
    case overview
}

/// Holds the plan of one single day, or of one template, and every interaction its page offers.
/// Each day has its own store. So whatever is still open when the date changes (a name being
/// typed, an undo, a menu) can only ever reach the day it was started on.
@MainActor
@Observable
final class DayStore {
    struct Removal: Identifiable {
        let id = UUID()
        let item: PlanItem
        let previousID: UUID?
        let index: Int
    }

    /// A name being typed. Kept here, so that it is saved with its own day whatever happens on screen.
    struct Renaming {
        let anchorID: UUID
        var text: String
    }

    private(set) var plan: DayPlan
    private(set) var mode: PlanMode
    /// The most recent deletion, while it can still be undone.
    private(set) var lastRemoval: Removal?
    private(set) var renaming: Renaming?
    /// Counts up whenever someone tries to squeeze a pause away. Keyed by the block before the pause.
    private(set) var pauseResistance: [UUID: Int] = [:]

    /// Past days can only be looked at.
    var isReadOnly = false
    /// How the iPhone carried out this day so far.
    var run: DayRun?
    /// A template has no date: nothing is carried out on it, and its clock never changes.
    let isTemplate: Bool
    @ObservationIgnored var clock: () -> Date = { .now }
    /// Called after every change to the plan or its status.
    @ObservationIgnored var onChange: ((DayStore) -> Void)?

    init(plan: DayPlan = .newDay(), mode: PlanMode = .planning, isTemplate: Bool = false) {
        self.plan = plan
        self.mode = mode
        self.isTemplate = isTemplate
    }

    var day: CalendarDay { plan.day }
    var status: PlanStatus { mode == .planning ? .draft : .planned }
    var isPlanning: Bool { mode == .planning && !isReadOnly }
    /// The overview also keeps what was carried out differently. Planning only ever shows the plan itself.
    var rows: [TimelineRow] {
        let shown = isPlanning ? plan : run?.combined(with: plan) ?? plan
        return shown.rows(showsSlots: isPlanning)
    }

    // MARK: Times

    /// Worked out anew whenever it is asked for, and never saved.
    var forecast: DayForecast {
        guard isTemplate else { return DayForecast(plan, run: run, at: clock()) }
        return DayForecast(DayPlan(day: CalendarDay(year: 2001, month: 1, day: 1), items: plan.items), in: .gmt)
    }

    /// What is still open moves on with the time while the day is being carried out.
    var forecastFollowsClock: Bool {
        guard !isTemplate, let run, run.hasBegun, !run.isLeft else { return false }
        return run.phase != .finished
    }

    /// The wish for the phase after an anchor. `nil` takes it back.
    func setStart(_ start: PhaseStart?, for anchorID: UUID) {
        guard isPlanning, var anchor = self.anchor(anchorID), anchor.start != start else { return }
        anchor.start = start
        plan.update(anchor)
        onChange?(self)
    }

    // MARK: Mode

    func toggleMode() {
        guard !isReadOnly else { return }
        commitRenaming()
        mode = isPlanning ? .overview : .planning
        lastRemoval = nil
        onChange?(self)
    }

    /// Replaces the whole day with a copy of the template.
    func apply(_ template: DayTemplate) {
        guard isPlanning else { return }
        plan = DayPlan(day: day, items: template.makeItems())
        lastRemoval = nil
        pauseResistance = [:]
        onChange?(self)
    }

    /// Starts over with other contents, for templates.
    func reset(to items: [PlanItem], mode: PlanMode) {
        plan = DayPlan(day: day, items: items)
        self.mode = mode
        renaming = nil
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
        onChange?(self)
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
        onChange?(self)
    }

    func update(_ block: ActivityBlock) {
        guard isPlanning else { return }
        plan.update(block)
        onChange?(self)
    }

    func setPause(after blockID: UUID, minutes: Int) {
        guard isPlanning, let index = plan.index(of: blockID),
              var block = plan.items[index].block else { return }
        block.pauseAfterMinutes = minutes
        plan.update(block)
        onChange?(self)
    }

    func startRenaming(_ anchor: Anchor) {
        guard isPlanning else { return }
        commitRenaming()
        renaming = Renaming(anchorID: anchor.id, text: anchor.name)
    }

    func typeName(_ text: String) {
        renaming?.text = text
    }

    /// With an ID, only if that very anchor is still being renamed.
    func commitRenaming(of anchorID: UUID? = nil) {
        guard let renaming, anchorID == nil || renaming.anchorID == anchorID else { return }
        self.renaming = nil
        guard let anchor = self.anchor(renaming.anchorID) else { return }
        rename(anchor, to: renaming.text)
    }

    /// Also accepted after planning ended or the day has passed: that is what completes a name still being typed.
    func rename(_ anchor: Anchor, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var current = self.anchor(anchor.id), name != current.name else { return }
        current.name = name
        plan.update(current)
        onChange?(self)
    }

    func setSymbol(_ symbol: String, for anchorID: UUID) {
        guard isPlanning, var anchor = self.anchor(anchorID), anchor.symbol != symbol else { return }
        anchor.symbol = symbol
        plan.update(anchor)
        onChange?(self)
    }

    private func anchor(_ id: UUID) -> Anchor? {
        plan.index(of: id).flatMap { plan.items[$0].anchor }
    }

    func duplicate(_ block: ActivityBlock) {
        guard isPlanning, let index = plan.index(of: block.id) else { return }
        plan.insert(.block(block.duplicated()), at: index + 1)
        onChange?(self)
    }

    func remove(_ id: UUID) {
        guard isPlanning, let index = plan.index(of: id) else { return }
        let previousID = index > 0 ? plan.items[index - 1].id : nil
        guard let item = plan.remove(id) else { return }
        lastRemoval = Removal(item: item, previousID: previousID, index: index)
        onChange?(self)
    }

    func undoRemoval() {
        guard isPlanning, let removal = lastRemoval else { return }
        plan.insert(removal.item, after: removal.previousID, fallbackIndex: removal.index)
        lastRemoval = nil
        onChange?(self)
    }

    /// Without an ID, whatever can be undone is given up, for example when leaving the day.
    func dismissUndo(_ id: Removal.ID? = nil) {
        guard id == nil || lastRemoval?.id == id else { return }
        lastRemoval = nil
    }
}

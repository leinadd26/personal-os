import Foundation

/// One entry in the day's sequence. Pauses are intentionally not items: they are derived.
enum PlanItem: Identifiable, Codable, Hashable, Sendable {
    case anchor(Anchor)
    case block(ActivityBlock)

    var id: UUID {
        switch self {
        case .anchor(let anchor): anchor.id
        case .block(let block): block.id
        }
    }

    var block: ActivityBlock? {
        if case .block(let block) = self { block } else { nil }
    }

    var anchor: Anchor? {
        if case .anchor(let anchor) = self { anchor } else { nil }
    }

    var isAnchor: Bool { anchor != nil }
}

/// What the timeline displays: the plan's items plus derived pauses and drop slots.
enum TimelineRow: Identifiable, Hashable, Sendable {
    case anchor(Anchor, isFirst: Bool, isLast: Bool)
    case block(ActivityBlock)
    case pause(after: UUID, minutes: Int)
    case slot(after: UUID?, isLast: Bool)

    var id: String {
        switch self {
        case .anchor(let anchor, _, _): anchor.id.uuidString
        case .block(let block): block.id.uuidString
        case .pause(let blockID, _): "pause-\(blockID.uuidString)"
        case .slot(let anchorID, _): "slot-\(anchorID?.uuidString ?? "day")"
        }
    }

    /// The plan item behind this row, or `nil` for derived rows.
    var itemID: UUID? {
        switch self {
        case .anchor(let anchor, _, _): anchor.id
        case .block(let block): block.id
        case .pause, .slot: nil
        }
    }
}

/// The ordered plan of a single day. A pure value type, free of UI concerns.
struct DayPlan: Codable, Hashable, Sendable {
    let day: CalendarDay
    private(set) var items: [PlanItem]

    init(day: CalendarDay = CalendarDay(.now), items: [PlanItem]) {
        self.day = day
        self.items = items
    }

    /// A new day starts with the default anchors and no activity blocks.
    static func newDay(_ day: CalendarDay = CalendarDay(.now)) -> DayPlan {
        DayPlan(day: day, items: Anchor.newDayDefaults().map(PlanItem.anchor))
    }

    /// Still exactly what a new day starts with. A changed name or symbol already counts as the user's own.
    var isUntouched: Bool {
        let defaults = Anchor.newDayDefaults()
        guard items.count == defaults.count else { return false }
        return zip(items, defaults).allSatisfy { item, original in
            guard case .anchor(let anchor) = item else { return false }
            return anchor.name == original.name && anchor.symbol == original.symbol && anchor.start == nil
        }
    }

    // MARK: Derived rows

    /// - Parameter showsSlots: adds a drop slot to every phase that has no block yet.
    func rows(showsSlots: Bool) -> [TimelineRow] {
        guard !items.isEmpty else {
            return showsSlots ? [.slot(after: nil, isLast: true)] : []
        }

        var rows: [TimelineRow] = []
        for (index, item) in items.enumerated() {
            let next = index + 1 < items.count ? items[index + 1] : nil
            switch item {
            case .anchor(let anchor):
                let needsSlot = showsSlots && next?.block == nil
                rows.append(.anchor(
                    anchor,
                    isFirst: index == 0,
                    isLast: next == nil
                ))
                if needsSlot {
                    rows.append(.slot(after: anchor.id, isLast: next == nil))
                }
            case .block(let block):
                rows.append(.block(block))
                if next?.block != nil {
                    rows.append(.pause(after: block.id, minutes: block.pauseAfterMinutes))
                }
            }
        }
        return rows
    }

    // MARK: Mutations

    func index(of id: UUID) -> Int? {
        items.firstIndex { $0.id == id }
    }

    mutating func insert(_ item: PlanItem, at index: Int) {
        items.insert(item, at: min(max(index, 0), items.count))
    }

    /// Inserts directly behind another item; falls back to `fallbackIndex` if that item is gone.
    mutating func insert(_ item: PlanItem, after previousID: UUID?, fallbackIndex: Int) {
        if let previousID, let previous = index(of: previousID) {
            insert(item, at: previous + 1)
        } else {
            insert(item, at: fallbackIndex)
        }
    }

    @discardableResult
    mutating func remove(_ id: UUID) -> PlanItem? {
        guard let index = index(of: id) else { return nil }
        return items.remove(at: index)
    }

    mutating func update(_ block: ActivityBlock) {
        guard let index = index(of: block.id) else { return }
        items[index] = .block(block)
    }

    mutating func update(_ anchor: Anchor) {
        guard let index = index(of: anchor.id) else { return }
        items[index] = .anchor(anchor)
    }

    /// Adopts a new order. IDs that are unknown are ignored; the set of items never changes.
    mutating func reorder(to ids: [UUID]) {
        let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let reordered = ids.compactMap { lookup[$0] }
        guard reordered.count == items.count else { return }
        items = reordered
    }
}

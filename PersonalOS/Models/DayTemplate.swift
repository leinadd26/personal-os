import Foundation

/// A ready-made day. Applying it copies everything, so the day and the template stay independent.
/// It knows neither a date nor whether planning is finished.
struct DayTemplate: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var items: [PlanItem]
    var isArchived = false

    /// Anchors and pauses do not count.
    var blockCount: Int { items.count { !$0.isAnchor } }

    /// Fresh copies with their own identity.
    func makeItems() -> [PlanItem] { items.copies() }
}

extension [PlanItem] {
    /// The same content with new identities.
    func copies() -> [PlanItem] {
        map { item in
            switch item {
            case .anchor(let anchor): .anchor(Anchor(name: anchor.name, symbol: anchor.symbol, start: anchor.start))
            case .block(let block): .block(block.duplicated())
            }
        }
    }
}

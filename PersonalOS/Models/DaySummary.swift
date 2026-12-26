import Foundation

/// A day at a glance for the month view: which activities it contains and how often.
/// Counts activity blocks only, never pauses or anchors.
struct DaySummary: Hashable, Sendable {
    struct Group: Hashable, Sendable, Identifiable {
        let kind: BlockKind
        /// `nil` for blocks without a chosen activity; they show their kind instead.
        let activity: Activity?
        var count: Int

        var id: String { "\(kind.rawValue)-\(activity?.id ?? "")" }
        var name: String { activity?.name ?? kind.title }
    }

    let blockCount: Int
    /// Most frequent first; equally frequent ones in the order of the day.
    let groups: [Group]

    /// - Parameter current: looks up what an activity is called today.
    init(_ plan: DayPlan, current: (Activity) -> Activity = { $0 }) {
        let blocks = plan.items.compactMap(\.block)
        var groups: [Group] = []
        for block in blocks {
            let new = Group(kind: block.kind, activity: block.activity.map(current), count: 1)
            if let index = groups.firstIndex(where: { $0.id == new.id }) {
                groups[index].count += 1
            } else {
                groups.append(new)
            }
        }
        blockCount = blocks.count
        self.groups = Self.sorted(groups)
    }

    /// The most frequent groups. If the day mixes both kinds and there is room for two, both appear.
    func top(_ limit: Int) -> [Group] {
        var top = Array(groups.prefix(limit))
        guard limit >= 2, top.count == limit else { return top }
        let kinds = Set(top.map(\.kind))
        if kinds.count == 1, let other = groups.first(where: { !kinds.contains($0.kind) }) {
            top[limit - 1] = other
        }
        return top
    }

    /// Blocks that are not part of the shown groups.
    func remaining(besides shown: [Group]) -> Int {
        blockCount - shown.reduce(0) { $0 + $1.count }
    }

    /// `sorted` alone does not promise to keep the order of equal elements.
    private static func sorted(_ groups: [Group]) -> [Group] {
        groups.enumerated()
            .sorted { ($0.element.count, $1.offset) > ($1.element.count, $0.offset) }
            .map(\.element)
    }
}

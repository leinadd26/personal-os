import Foundation
import Testing
@testable import PersonalOS

@MainActor
struct DayPlanTests {
    private func pauses(_ store: DayStore) -> [UUID] {
        store.rows.compactMap { row -> UUID? in
            guard case .pause(let id, _) = row else { return nil }
            return id
        }
    }

    private func makeStore(_ items: [PlanItem]) -> DayStore {
        DayStore(plan: DayPlan(items: items))
    }

    @Test func newDayHasDefaultAnchorsAndNoBlocks() {
        let plan = DayPlan.newDay()
        #expect(plan.items.count == 3)
        let blocks = plan.items.compactMap(\.block)
        #expect(blocks.isEmpty)
    }

    @Test func pausesOnlyExistBetweenBlocksOfTheSamePhase() {
        let a = ActivityBlock(kind: .productive), b = ActivityBlock(kind: .sport), c = ActivityBlock(kind: .sport)
        let store = makeStore([.block(a), .block(b), .anchor(Anchor(name: "Mittag")), .block(c)])
        #expect(pauses(store) == [a.id])
    }

    @Test func defaults() {
        #expect(ActivityBlock(kind: .productive).durationMinutes == 60)
        #expect(ActivityBlock(kind: .sport).durationMinutes == nil)
        #expect(ActivityBlock(kind: .productive).pauseAfterMinutes == 20)
    }

    @Test func droppingAroundASlotLandsInThatPhase() {
        let store = DayStore()
        // Rows: Frühstück, slot, Mittagessen, slot, Abendessen, slot
        store.insert([.sport], atRow: 4)
        #expect(store.plan.items[2].block?.kind == .sport)
    }

    @Test func droppingIntoAFullyClearedDayWorks() {
        let store = makeStore([])
        #expect(store.rows.count == 1)
        store.insert([.anchor], atRow: 1)
        #expect(store.plan.items.count == 1)
    }

    @Test(arguments: [(0, 2), (2, 1)])
    func squeezingAPauseKeepsThePlanAndResists(source: Int, destination: Int) {
        let a = ActivityBlock(kind: .productive), b = ActivityBlock(kind: .sport)
        let store = makeStore([.block(a), .block(b)])
        let before = store.plan
        store.moveRows(from: [source], to: destination)
        #expect(store.plan == before)
        #expect(store.pauseResistance[a.id] == 1)
    }

    @Test func reorderingRearrangesPauses() {
        let a = ActivityBlock(kind: .productive), b = ActivityBlock(kind: .sport)
        let store = makeStore([.block(a), .block(b)])
        store.moveRows(from: [0], to: 3)
        #expect(store.plan.items.map(\.id) == [b.id, a.id])
        #expect(pauses(store) == [b.id])
    }

    @Test func duplicateSitsBelowAndKeepsEverything() throws {
        let block = ActivityBlock(
            kind: .productive,
            activity: SampleCatalog.productiveActivities[0],
            workspace: SampleCatalog.workspaces[0],
            durationMinutes: 90,
            pauseAfterMinutes: 10
        )
        let store = makeStore([.block(block)])
        store.duplicate(block)
        let copy = try #require(store.plan.items.last?.block)
        #expect(copy.id != block.id)
        #expect(copy.activity == block.activity)
        #expect(copy.workspace == block.workspace)
        #expect(copy.durationMinutes == 90)
        #expect(copy.pauseAfterMinutes == 10)
        #expect(pauses(store) == [block.id])
    }

    @Test func undoRestoresPosition() {
        let store = DayStore(plan: .sample())
        let before = store.plan
        store.remove(before.items[2].id)
        #expect(store.plan != before)
        store.undoRemoval()
        #expect(store.plan == before)
        #expect(store.lastRemoval == nil)
    }

    @Test func overviewIsReadOnlyAndHidesSlots() {
        let store = DayStore()
        store.toggleMode()
        store.append(.productive)
        #expect(store.plan.items.count == 3)
        #expect(store.rows.count == 3)
    }

    @Test func aNameStillBeingTypedSurvivesFinishing() {
        let store = DayStore()
        guard case .anchor(let anchor)? = store.plan.items.first else {
            Issue.record("A new day starts with an anchor")
            return
        }
        store.toggleMode()
        store.rename(anchor, to: "Frühstück spät")
        guard case .anchor(let renamed)? = store.plan.items.first else { return }
        #expect(renamed.name == "Frühstück spät")
    }

    @Test func aNewDayStartsFresh() {
        var now = Date.now
        let sample = DayEntry(status: .planned, plan: .sample())
        let planner = PlannerStore(samples: [sample], now: { now })
        now = now.addingTimeInterval(2 * 86_400)
        planner.refreshToday()
        let store = planner.store(for: planner.today)
        #expect(store.isPlanning)
        #expect(store.plan.items.count == 3)
    }
}

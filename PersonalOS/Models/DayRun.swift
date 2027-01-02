import Foundation

/// Measures one block by points in time, never by counting. So neither the background nor a
/// restart loses or doubles anything.
struct Stopwatch: Codable, Hashable, Sendable {
    let startedAt: Date
    /// What was measured before the latest interruption.
    private(set) var recorded: TimeInterval = 0
    /// `nil` while stopped.
    private(set) var runningSince: Date?

    init(startedAt: Date) {
        self.startedAt = startedAt
        runningSince = startedAt
    }

    var isRunning: Bool { runningSince != nil }

    func elapsed(at now: Date) -> TimeInterval {
        // A clock that was set back must not take away time.
        recorded + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    mutating func stop(at now: Date) {
        recorded = elapsed(at: now)
        runningSince = nil
    }

    mutating func resume(at now: Date) {
        if runningSince == nil { runningSince = now }
    }
}

/// How a planned day is carried out: which block it is at and what has been measured.
/// Belongs to the plan's day, also when a block runs past midnight.
struct DayRun: Identifiable, Codable, Hashable, Sendable {
    enum Phase: Codable, Hashable, Sendable {
        /// The block waits for as long as it takes.
        case ready(UUID)
        case active(UUID, Stopwatch)
        case pause(after: UUID, since: Date)
        case finished
    }

    enum Step: String, Hashable, Sendable {
        case start
        /// Freezes the time of a sport block.
        case stop
        case resume
        case finish
        case endPause
    }

    struct Completion: Identifiable, Codable, Hashable, Sendable {
        let id: UUID
        let blockID: UUID
        let startedAt: Date
        let endedAt: Date
        /// Without interruptions.
        let seconds: TimeInterval
    }

    var version = 1
    let id: UUID
    /// The plan as it was at the first start, with later changes to what had not begun yet.
    private(set) var plan: DayPlan
    let isExample: Bool
    private(set) var phase: Phase
    private(set) var completions: [Completion] = []
    /// When the last step was taken.
    private(set) var changedAt: Date
    /// The user has moved on to another day.
    var isLeft = false
    /// A new plan the user decided against.
    var declinedPlan: DayPlan?

    /// `nil` if the plan has no block to carry out.
    init?(plan: DayPlan, isExample: Bool = false, at now: Date) {
        guard let first = plan.items.lazy.compactMap(\.block).first else { return nil }
        id = UUID()
        self.plan = plan
        self.isExample = isExample
        phase = .ready(first.id)
        changedAt = now
    }

    var day: CalendarDay { plan.day }
    var blocks: [ActivityBlock] { plan.items.compactMap(\.block) }

    // MARK: Where the day is

    /// The block that waits or runs. `nil` during a pause and at the end.
    var currentBlock: ActivityBlock? {
        switch phase {
        case .ready(let id), .active(let id, _): block(id)
        case .pause, .finished: nil
        }
    }

    /// The block after the running pause.
    var blockAfterPause: ActivityBlock? {
        if case .pause(let id, _) = phase { block(after: id) } else { nil }
    }

    /// The block before the running pause.
    var blockBeforePause: ActivityBlock? {
        if case .pause(let id, _) = phase { block(id) } else { nil }
    }

    /// Only while a pause runs.
    var pauseMinutes: Int? {
        // Also if the block that was to follow has been taken off the plan meanwhile.
        if case .pause(let id, _) = phase { block(id)?.pauseAfterMinutes } else { nil }
    }

    /// The anchor right before the waiting block.
    var anchorBeforeBlock: Anchor? {
        guard case .ready(let id) = phase, let index = plan.index(of: id), index > 0 else { return nil }
        return plan.items[index - 1].anchor
    }

    /// Counted from 1.
    var position: Int? {
        currentBlock.flatMap { current in blocks.firstIndex { $0.id == current.id } }.map { $0 + 1 }
    }

    var hasBegun: Bool {
        if case .ready = phase { !completions.isEmpty } else { true }
    }

    var isActive: Bool {
        if case .active = phase { true } else { false }
    }

    /// Time is passing: a block that is not stopped, or a pause.
    var isMeasuring: Bool {
        switch phase {
        case .active(_, let watch): watch.isRunning
        case .pause: true
        case .ready, .finished: false
        }
    }

    func completion(of blockID: UUID) -> Completion? {
        completions.last { $0.blockID == blockID }
    }

    func seconds(of blockID: UUID) -> TimeInterval? { completion(of: blockID)?.seconds }

    /// The timeline before and after the current entry. Past pauses are left out. The anchor right
    /// before a waiting block belongs to that block, it joins the past with the start.
    var timeline: (past: [TimelineRow], upcoming: [TimelineRow]) {
        let rows = plan.rows(showsSlots: false)
        let current: String? = switch phase {
        case .ready(let id), .active(let id, _): id.uuidString
        case .pause(let id, _): TimelineRow.pause(after: id, minutes: 0).id
        case .finished: nil
        }
        var pastCount = rows.count, upcomingStart = rows.count
        if let index = rows.firstIndex(where: { $0.id == current }) {
            (pastCount, upcomingStart) = (index, index + 1)
        } else if case .pause(let id, _) = phase, let index = rows.firstIndex(where: { $0.itemID == id }) {
            // The pause runs, although the changed plan has none here any more.
            (pastCount, upcomingStart) = (index + 1, index + 1)
        }
        var past = rows[..<pastCount].filter { if case .pause = $0 { false } else { true } }
        if anchorBeforeBlock != nil { past.removeLast() }
        return (past, Array(rows.dropFirst(upcomingStart)))
    }

    /// Whether starting the current block was the last step.
    var hasJustStarted: Bool {
        if case .active(_, let watch) = phase { watch.isRunning && watch.startedAt == changedAt } else { false }
    }

    /// Identifies one state of one run by its ID, the block, what is happening and the last step.
    /// Every step leads to a new one.
    var token: String {
        let place = switch phase {
        case .ready(let id): "ready-\(id)"
        case .active(let id, let watch): "\(watch.isRunning ? "running" : "stopped")-\(id)"
        case .pause(let id, _): "pause-\(id)"
        case .finished: "finished"
        }
        // Exact, unlike a written date.
        return "\(id)/\(place)/\(changedAt.timeIntervalSinceReferenceDate.bitPattern)"
    }

    // MARK: Steps

    /// The main action at this moment. `nil` at the end of the day.
    var nextStep: Step? {
        switch phase {
        case .ready: .start
        case .active(let id, let watch): watch.isRunning && !hasPlannedDuration(id) ? .stop : .finish
        case .pause: .endPause
        case .finished: nil
        }
    }

    /// Takes a step if it fits the present phase. Returns whether it did.
    @discardableResult
    mutating func perform(_ step: Step, at now: Date) -> Bool {
        switch (phase, step) {
        case (.ready(let id), .start):
            phase = .active(id, Stopwatch(startedAt: now))
        case (.active(let id, var watch), .stop) where watch.isRunning && !hasPlannedDuration(id):
            watch.stop(at: now)
            phase = .active(id, watch)
        case (.active(let id, var watch), .resume) where !watch.isRunning:
            watch.resume(at: now)
            phase = .active(id, watch)
        // Sport has to be stopped first.
        case (.active(let id, let watch), .finish) where !watch.isRunning || hasPlannedDuration(id):
            completions.append(Completion(id: UUID(), blockID: id, startedAt: watch.startedAt, endedAt: now, seconds: watch.elapsed(at: now)))
            if pauseMinutes(after: id) != nil {
                phase = .pause(after: id, since: now)
            } else {
                phase = block(after: id).map { .ready($0.id) } ?? .finished
            }
        case (.pause(let id, _), .endPause):
            phase = block(after: id).map { .ready($0.id) } ?? .finished
        default:
            return false
        }
        changedAt = now
        return true
    }

    // MARK: A changed plan

    enum Adoption: Hashable, Sendable {
        case unchanged
        case changed
        /// Nothing in the new plan can be recognised. The run stays as it is until the user decides.
        case unclear
    }

    /// Takes over what a newly confirmed plan changes about the part that has not begun.
    /// - Parameter evenIfUnclear: the user wants the new plan although nothing in it can be recognised.
    mutating func adopt(_ new: DayPlan, evenIfUnclear: Bool = false) -> Adoption {
        guard new.day == day, !isExample, evenIfUnclear || new != declinedPlan else { return .unchanged }
        guard let combined = combined(with: new, evenIfUnclear: evenIfUnclear) else { return .unclear }
        guard combined != plan, combined.items.contains(where: { !$0.isAnchor }) else { return .unchanged }
        plan = combined
        switch phase {
        // Never starts anything: the next block only waits.
        case .ready, .finished: phase = firstWaiting.map { .ready($0.id) } ?? .finished
        case .active, .pause: break
        }
        return .changed
    }

    /// What has been carried out and what is running, followed by the rest of the new plan. An actual
    /// start counts more than a change. `nil` if the two plans have nothing in common.
    func combined(with new: DayPlan, evenIfUnclear: Bool = false) -> DayPlan? {
        guard let latest = latestBegun, let index = plan.index(of: latest) else { return new }
        var begun = Array(plan.items[...index])
        let known = Set(plan.items.map(\.id)), begunIDs = Set(begun.map(\.id))
        guard evenIfUnclear || new.items.contains(where: { known.contains($0.id) }) else { return nil }

        // The pause after a running block has not begun either, and the buffer of sport measures nothing.
        if isActive, var block = begun[index].block, let changed = new.index(of: latest).flatMap({ new.items[$0].block }) {
            block.pauseAfterMinutes = changed.pauseAfterMinutes
            block.bufferMinutes = changed.bufferMinutes
            begun[index] = .block(block)
        }

        // How far the day has come in the order of the new plan.
        let reached = new.items.lastIndex { !$0.isAnchor && begunIDs.contains($0.id) }
            ?? new.items.lastIndex { begunIDs.contains($0.id) } ?? -1
        let rest = new.items.enumerated().filter { position, item in
            // A block that was added further up is still to be done, an anchor there has passed.
            !begunIDs.contains(item.id) && (position > reached || !item.isAnchor)
        }
        return DayPlan(day: day, items: begun + rest.map(\.element))
    }

    /// The last block that was started.
    private var latestBegun: UUID? {
        switch phase {
        case .active(let id, _), .pause(let id, _): id
        case .ready, .finished: completions.last?.blockID
        }
    }

    private var firstWaiting: ActivityBlock? {
        guard let latestBegun else { return blocks.first }
        return block(after: latestBegun)
    }

    // MARK: Progress of a block

    enum BlockProgress: Hashable, Sendable {
        case running(since: Date)
        case stopped(TimeInterval)
        case ended(TimeInterval)
    }

    /// `nil` if the block has not begun.
    func progress(of blockID: UUID) -> BlockProgress? {
        if case .active(blockID, let watch) = phase {
            return watch.isRunning ? .running(since: watch.startedAt) : .stopped(watch.recorded)
        }
        return seconds(of: blockID).map { .ended($0) }
    }

    /// When the pause after a block began, while it is still running.
    func pauseStart(after blockID: UUID) -> Date? {
        if case .pause(blockID, let since) = phase { since } else { nil }
    }

    // MARK: Plan

    private func block(_ id: UUID) -> ActivityBlock? {
        blocks.first { $0.id == id }
    }

    private func block(after id: UUID) -> ActivityBlock? {
        let blocks = self.blocks
        guard let index = blocks.firstIndex(where: { $0.id == id }), index + 1 < blocks.count else { return nil }
        return blocks[index + 1]
    }

    /// `nil` if an anchor or the end of the day follows.
    private func pauseMinutes(after id: UUID) -> Int? {
        plan.rows(showsSlots: false).lazy.compactMap { row in
            if case .pause(after: id, minutes: let minutes) = row { minutes } else { nil }
        }.first
    }

    private func hasPlannedDuration(_ id: UUID) -> Bool {
        block(id)?.kind.hasPlannedDuration ?? true
    }
}

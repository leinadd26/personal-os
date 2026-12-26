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

    enum Step: Hashable, Sendable {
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
    /// The plan as it was at the first start.
    let plan: DayPlan
    let isExample: Bool
    private(set) var phase: Phase
    private(set) var completions: [Completion] = []
    /// When the last step was taken.
    private(set) var changedAt: Date
    /// The user has moved on to another day.
    var isLeft = false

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
        if case .pause(let id, _) = phase { pauseMinutes(after: id) } else { nil }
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

    func seconds(of blockID: UUID) -> TimeInterval? {
        completions.last { $0.blockID == blockID }?.seconds
    }

    /// The timeline before and after the current entry. Past pauses are left out. The anchor right
    /// before a waiting block belongs to that block, it joins the past with the start.
    var timeline: (past: [TimelineRow], upcoming: [TimelineRow]) {
        let rows = plan.rows(showsSlots: false)
        let current: String? = switch phase {
        case .ready(let id), .active(let id, _): id.uuidString
        case .pause(let id, _): TimelineRow.pause(after: id, minutes: 0).id
        case .finished: nil
        }
        let index = rows.firstIndex { $0.id == current } ?? rows.count
        var past = rows[..<index].filter { if case .pause = $0 { false } else { true } }
        if anchorBeforeBlock != nil { past.removeLast() }
        return (past, Array(rows.dropFirst(index + 1)))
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

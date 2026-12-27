import ActivityKit
import Foundation

/// Not to be confused with the app's own `Activity`.
private typealias LiveActivity = ActivityKit.Activity<DayActivityAttributes>

/// Shows the running day on the lock screen and in the Dynamic Island. It only ever repeats what the
/// run says. Without permission, or if the user takes it away, everything else works as before.
@MainActor
final class DayActivityPresenter {
    private var latest: Task<Void, Never>?

    /// - Parameters:
    ///   - mayStart: whether the user has just started a block. Otherwise only an existing one changes.
    ///   - wasRefused: a tap took no step. Its action looks touched until it is drawn again.
    func show(_ run: DayRun?, library: LibraryStore, mayStart: Bool = false, wasRefused: Bool = false) async {
        await show(run.flatMap { DayActivityAttributes.ContentState($0, library: library) }, runID: run?.id, mayStart: mayStart, wasRefused: wasRefused)
    }

    func show(_ state: DayActivityAttributes.ContentState?, runID: UUID?, mayStart: Bool, wasRefused: Bool = false) async {
        let previous = latest
        // One after the other, so that an older state never arrives last.
        // Not on the main thread, where the app may be redrawing its own page at this moment.
        let next = Task.detached(priority: .userInitiated) {
            await previous?.value
            await Self.apply(state, runID: runID, mayStart: mayStart, wasRefused: wasRefused)
        }
        latest = next
        await next.value
    }

    private nonisolated static func apply(_ state: DayActivityAttributes.ContentState?, runID: UUID?, mayStart: Bool, wasRefused: Bool) async {
        var isShown = false
        for activity in LiveActivity.activities {
            let isAlive = activity.activityState == .active || activity.activityState == .stale
            guard var state, activity.attributes.runID == runID, isAlive, !isShown else {
                await activity.end(nil, dismissalPolicy: .immediate)
                continue
            }
            isShown = true
            let refusals = activity.content.state.refusals
            state.refusals = refusals
            if activity.content.state == state {
                guard wasRefused else { continue }
                state.refusals = (refusals ?? 0) + 1
            }
            await activity.update(content(state))
        }
        guard let state, let runID, !isShown, mayStart, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try? LiveActivity.request(attributes: DayActivityAttributes(runID: runID), content: content(state))
    }

    /// Becomes stale when it has to be drawn again: at the end of the planned time, to count the extra
    /// time, and when a stopwatch reaches an hour, to make room for it.
    private nonisolated static func content(_ state: DayActivityAttributes.ContentState) -> ActivityContent<DayActivityAttributes.ContentState> {
        ActivityContent(state: state, staleDate: state.nextRedraw(after: .now))
    }
}

extension DayActivityAttributes.ContentState {
    /// `nil` before the first start and at the end of the day.
    @MainActor
    init?(_ run: DayRun, library: LibraryStore) {
        guard run.hasBegun else { return nil }
        let token = run.token
        let symbol = { (block: ActivityBlock) in block.kind == .sport ? block.activity.map { library.current($0).symbol } : nil }
        switch run.phase {
        case .finished:
            return nil
        case .ready:
            guard let block = run.currentBlock else { return nil }
            self.init(phase: .ready, title: library.title(of: block), isSport: block.kind == .sport, symbol: symbol(block), minutes: block.durationMinutes, token: token)
        case .active(_, let watch):
            guard let block = run.currentBlock else { return nil }
            let isSport = block.kind == .sport
            let end = block.durationMinutes.map { watch.startedAt.addingTimeInterval(Double($0) * 60) }
            self.init(
                phase: watch.isRunning ? (isSport ? .sport : .focus) : .stopped,
                title: library.title(of: block),
                isSport: isSport,
                symbol: symbol(block),
                start: watch.runningSince.map { $0.addingTimeInterval(-watch.recorded) },
                end: end,
                recorded: watch.recorded,
                token: token
            )
        case .pause(_, let since):
            self.init(
                phase: .pause, title: "Pause", isSport: false,
                next: run.blockAfterPause.map { library.title(of: $0) },
                start: since, end: since.addingTimeInterval(Double(run.pauseMinutes ?? 0) * 60),
                token: token
            )
        }
    }
}

import ActivityKit
import Foundation

/// Not to be confused with the app's own `Activity`.
private typealias LiveActivity = ActivityKit.Activity<DayActivityAttributes>

/// Shows the running day on the lock screen and in the Dynamic Island. It only ever repeats what the
/// run says. Without permission, or if the user takes it away, everything else works as before.
@MainActor
final class DayActivityPresenter {
    private var latest: Task<Void, Never>?

    /// - Parameter mayStart: whether the user has just started a block. Otherwise only an existing one changes.
    func show(_ run: DayRun?, library: LibraryStore, mayStart: Bool = false) async {
        let state = run.flatMap { DayActivityAttributes.ContentState($0, library: library) }
        let runID = run?.id
        let previous = latest
        // One after the other, so that an older state never arrives last.
        let next = Task {
            await previous?.value
            await Self.apply(state, runID: runID, mayStart: mayStart)
        }
        latest = next
        await next.value
    }

    private nonisolated static func apply(_ state: DayActivityAttributes.ContentState?, runID: UUID?, mayStart: Bool) async {
        var isShown = false
        for activity in LiveActivity.activities {
            let isAlive = activity.activityState == .active || activity.activityState == .stale
            guard let state, activity.attributes.runID == runID, isAlive, !isShown else {
                await activity.end(nil, dismissalPolicy: .immediate)
                continue
            }
            isShown = true
            if activity.content.state != state { await activity.update(content(state)) }
        }
        guard let state, let runID, !isShown, mayStart, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try? LiveActivity.request(attributes: DayActivityAttributes(runID: runID), content: content(state))
    }

    /// Becomes stale when the planned time is over, so that it is drawn again and shows the extra time.
    private nonisolated static func content(_ state: DayActivityAttributes.ContentState) -> ActivityContent<DayActivityAttributes.ContentState> {
        ActivityContent(state: state, staleDate: state.end.flatMap { $0 > .now ? $0 : nil })
    }
}

extension DayActivityAttributes.ContentState {
    /// `nil` before the first start and at the end of the day.
    @MainActor
    init?(_ run: DayRun, library: LibraryStore) {
        guard run.hasBegun else { return nil }
        let token = run.token
        switch run.phase {
        case .finished:
            return nil
        case .ready:
            guard let block = run.currentBlock else { return nil }
            self.init(phase: .ready, title: library.title(of: block), isSport: block.kind == .sport, minutes: block.durationMinutes, token: token)
        case .active(_, let watch):
            guard let block = run.currentBlock else { return nil }
            let isSport = block.kind == .sport
            let end = block.durationMinutes.map { watch.startedAt.addingTimeInterval(Double($0) * 60) }
            self.init(
                phase: watch.isRunning ? (isSport ? .sport : .focus) : .stopped,
                title: library.title(of: block),
                isSport: isSport,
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

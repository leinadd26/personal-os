import Foundation

/// What of the to-dos is open on screen, and when the pill may catch the eye. One per app, because
/// the quick entry is also asked for from outside.
@MainActor
@Observable
final class TodoDesk {
    /// The entry being written. Kept until it is saved or discarded, whatever happens around it.
    var draft: TodoDraft?
    /// The form opens with the choice of a time.
    var picksTime = false
    /// The list of a day.
    private(set) var isListOpen = false
    /// Counts up with every request from outside, so that the page can make room.
    private(set) var captureRequests = 0
    /// Counts up whenever the light may run across the pill.
    private(set) var glints = 0

    @ObservationIgnored private var gate = GlintGate()
    @ObservationIgnored private var isGlintWaiting = false

    /// From the Action Button and the other controls. A draft that is already open stays as it is.
    func capture(on day: CalendarDay) {
        if draft == nil { draft = TodoDraft(day: day, today: day) }
        captureRequests += 1
    }

    func showList() { isListOpen = true }
    func closeList() { isListOpen = false }

    // MARK: The light

    /// A reason to look: the app was opened, something was added, a pause has begun.
    /// - Parameter isCovered: something lies above the pill, so it waits until that is gone.
    func glint(count: Int, isFocusing: Bool, isCovered: Bool, at now: Date = .now) {
        // A running block is never interrupted, not even afterwards. Its pause is a reason of its own.
        guard count > 0, !isFocusing else { return isGlintWaiting = false }
        guard !isCovered else { return isGlintWaiting = true }
        isGlintWaiting = false
        if gate.opens(at: now) { glints += 1 }
    }

    func uncover(count: Int, isFocusing: Bool, at now: Date = .now) {
        if isGlintWaiting { glint(count: count, isFocusing: isFocusing, isCovered: false, at: now) }
    }
}

/// Events shortly after each other count as one.
struct GlintGate {
    static let interval: TimeInterval = 4
    private var last: Date?

    mutating func opens(at now: Date) -> Bool {
        if let last, abs(now.timeIntervalSince(last)) < Self.interval { return false }
        last = now
        return true
    }
}

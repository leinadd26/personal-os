import ActivityKit
import AppIntents
import Foundation

/// The day on the lock screen and in the Dynamic Island. Belongs to the app and to the widget
/// extension. The state carries everything the extension shows, so the two need no shared storage.
struct DayActivityAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable, Sendable {
        case ready, focus, sport, stopped, pause
    }

    struct ContentState: Codable, Hashable, Sendable {
        var phase: Phase
        /// The block it is about, during a pause "Pause".
        var title: String
        var isSport: Bool
        /// The symbol of the sport activity.
        var symbol: String?
        /// During a pause the block that follows.
        var next: String?
        /// When the time began. For sport moved forward by every interruption.
        var start: Date?
        /// When the planned time is over. Nothing happens at that moment.
        var end: Date?
        /// The frozen time of a stopped sport block.
        var recorded: TimeInterval = 0
        /// The planned minutes of a waiting block.
        var minutes: Int?
        /// The state of the run that this was made from. A step only counts for exactly this one.
        var token: String
        /// Counts taps that took no step, so that the action touched is drawn anew.
        var refusals: Int?
    }

    let runID: UUID
}

extension DayActivityAttributes.ContentState {
    /// The next moment at which the display needs another layout. In between the system lets the time run.
    func nextRedraw(after now: Date) -> Date? {
        switch phase {
        case .focus, .pause:
            guard let end, end > now else { return nil }
            let left = end.timeIntervalSince(now)
            // Early enough for the last minute, however late the system draws. For a short pause that
            // means right after the quick first drawing.
            return left > Self.secondsPart ? end - Self.secondsPart : isNearEnd(at: now) ? end : now + 10
        case .sport:
            guard let start else { return nil }
            return [1, 10].map { start.addingTimeInterval($0 * 3600) }.first { $0 > now }
        case .ready, .stopped:
            return nil
        }
    }

    /// The last minutes show more than one kind of time, which takes the system several times as long
    /// to draw. So this waits until they are near, and a step just taken shows at once.
    func isNearEnd(at now: Date) -> Bool {
        end.map { $0.timeIntervalSince(now) <= Self.nearEnd } ?? false
    }

    /// From here on, "5:59", the seconds are shown.
    static let secondsPart: TimeInterval = 359

    /// The last minute is the first to need it. The system may draw more than a minute late.
    private static let nearEnd: TimeInterval = 150
}

/// The steps the lock screen offers. The names are the ones the app's own steps use.
enum DayActivityStep: String, Sendable {
    case stop, resume, finish, endPause
}

/// Takes a step in the run. The system carries this out inside the app, which it starts for that if
/// necessary. So the step goes through the same store as every tap in the app.
struct TakeStepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tagesablauf fortsetzen"
    static let isDiscoverable = false
    /// Nothing private is shown. The system may still ask to unlock before it lets a tap through.
    static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

    @Parameter(title: "Schritt") var step: String
    @Parameter(title: "Stand") var token: String

    init() {}

    init(_ step: DayActivityStep, token: String) {
        self.step = step.rawValue
        self.token = token
    }

    /// Set by the app. The extension never carries a step out itself.
    @MainActor static var handler: (@MainActor (_ step: DayActivityStep, _ token: String, _ tapped: Date) async -> Void)?

    func perform() async throws -> some IntentResult {
        // Before anything else, so that no waiting is measured.
        let tapped = Date.now
        if let step = DayActivityStep(rawValue: step) { await Self.handler?(step, token, tapped) }
        return .result()
    }
}

enum DayActivityLink {
    /// Opens the app at the current block.
    static let current = URL(string: "personal-os://current")!
}

enum MeasuredTime {
    /// "04:17", from one hour on "1:04:17".
    static func text(_ elapsed: TimeInterval) -> String {
        // Forgives rounding of dates, which would otherwise hold back a full second.
        let seconds = max(0, Int((elapsed + 0.01).rounded(.down)))
        let short = String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60)
        return seconds < 3600 ? short : "\(seconds / 3600):\(short)"
    }
}

/// How the time of a planned block or pause reads, in the app and outside of it: whole minutes while
/// there is plenty, seconds for the last six, and with a plus once the planned time is over.
enum PlannedTime {
    struct Reading: Equatable {
        var value: String
        var unit: String?
        var text: String { unit.map { "\(value) \($0)" } ?? value }
    }

    /// - Parameter left: seconds until the planned end, negative after it.
    static func reading(left: TimeInterval) -> Reading {
        // Forgives rounding of dates, which would otherwise shift the display by a second.
        if left > 0.01 {
            let seconds = Int((left - 0.01).rounded(.up))
            return reading(seconds, minutes: (seconds + 59) / 60)
        }
        let seconds = Int((-left + 0.01).rounded(.down))
        var reading = reading(seconds, minutes: seconds / 60)
        if seconds > 0 { reading.value = "+" + reading.value }
        return reading
    }

    private static func reading(_ seconds: Int, minutes: Int) -> Reading {
        if seconds >= 360 { return Reading(value: "\(minutes)", unit: "min") }
        if seconds >= 60 { return Reading(value: String(format: "%d:%02d", seconds / 60, seconds % 60)) }
        return Reading(value: "\(seconds)", unit: "s")
    }
}

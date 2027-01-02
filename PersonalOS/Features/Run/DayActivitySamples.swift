#if DEBUG
import Foundation

extension DayActivityAttributes.ContentState {
    /// `-activity 3` shows one of the approved states without a run, to look at each of them.
    static var requestedSample: Self? {
        guard let name = UserDefaults.standard.string(forKey: "activity") else { return nil }
        return samples(at: .now)[name]
    }

    static func samples(at now: Date) -> [String: Self] {
        let long = "Wissenschaftliches Arbeiten"
        func focus(_ title: String, _ from: Double, _ to: Double) -> Self {
            Self(phase: .focus, title: title, isSport: false, start: now + from * 60, end: now + to * 60, token: "")
        }
        func pause(_ next: String, _ from: Double, _ to: Double) -> Self {
            Self(phase: .pause, title: "Pause", isSport: false, next: next, start: now + from * 60, end: now + to * 60, token: "")
        }
        func ready(_ title: String, _ minutes: Int?) -> Self {
            Self(phase: .ready, title: title, isSport: minutes == nil, symbol: minutes == nil ? "dumbbell" : nil, minutes: minutes, token: "")
        }
        func sport(_ title: String, _ seconds: Double) -> Self {
            Self(phase: .sport, title: title, isSport: true, symbol: "dumbbell", start: now - seconds, token: "")
        }
        func stopped(_ title: String, _ seconds: Double) -> Self {
            Self(phase: .stopped, title: title, isSport: true, symbol: "dumbbell", recorded: seconds, token: "")
        }
        return [
            "01-focus-ready": ready("Programmieren", 45),
            "02-focus": focus("Programmieren", -20, 25),
            "03-focus-over": focus("Programmieren", -48, -3.2),
            "04-pause": pause("Krafttraining", -4, 6),
            "05-pause-over": pause("Krafttraining", -12, -2.2),
            "06-sport-ready": ready("Krafttraining", nil),
            "07-sport": sport("Krafttraining", 4),
            "08-sport-stopped": stopped("Krafttraining", 16),
            "09-pause-after-sport": pause("Lesen", 0, 10),
            "10-last-ready": ready("Lesen", 2),
            "11-last": focus("Lesen", -0.1, 2),
            "21-long-focus": focus(long, -5, 90),
            "22-long-over": focus(long, -200, -125.2),
            "23-long-pause": pause(long, -4, 45),
            "24-long-sport": sport("Intervalltraining im Stadion", 3723),
            "25-long-stopped": stopped("Intervalltraining im Stadion", 36123),
            "26-hour-turns": sport("Krafttraining", 3585),
            "28-six-minutes": focus("Programmieren", -18.6, 6.35),
            "29-last-minute": pause("Lesen", -8.75, 1.25),
            "30-last-minutes": focus("Programmieren", -22.2, 2.8),
            "40-lab": Self(phase: .focus, title: "Labor", isSport: false, start: now - 23 * 60, end: now + 67 * 60 + 20, token: "lab"),
            "41-now": Self(phase: .focus, title: "Programmieren", isSport: false, start: now - 23 * 60, end: now + 67 * 60 + 20, token: "x"),
            "27-plan-ends": focus("Programmieren", -24.8, 0.2),
        ]
    }
}
#endif

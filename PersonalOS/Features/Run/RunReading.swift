import SwiftUI

/// What the timer shows at a point in time. Both orientations read the same.
struct RunReading: Equatable {
    var value: String
    /// `nil` where the value explains itself, like "5:20".
    var unit: String?
    var caption: String
    /// 0 to 1, `nil` without a planned duration.
    var progress: Double?
    /// When the planned time is over, counted from the actual start.
    var end: Date?
    var isOver = false

    init(_ run: DayRun, at now: Date) {
        switch run.phase {
        case .ready:
            if let minutes = run.currentBlock?.durationMinutes {
                self.init(value: "\(minutes)", unit: "min", caption: "Bereit zum Start")
            } else {
                self.init(value: Self.stopwatch(0), caption: "Bereit zum Start")
            }
        case .active(_, let watch):
            if let minutes = run.currentBlock?.durationMinutes {
                self.init(planned: minutes, elapsed: watch.elapsed(at: now), since: watch.startedAt)
            } else {
                self.init(value: Self.stopwatch(watch.elapsed(at: now)), caption: watch.isRunning ? "Verstrichen" : "Zeit gestoppt")
            }
        case .pause(_, let since):
            self.init(planned: run.pauseMinutes ?? 0, elapsed: now.timeIntervalSince(since), since: since)
        case .finished:
            self.init(value: "Fertig", caption: run.blocks.count == 1 ? "1 Block beendet" : "\(run.blocks.count) Blöcke beendet")
        }
    }

    private init(value: String, unit: String? = nil, caption: String) {
        self.value = value
        self.unit = unit
        self.caption = caption
    }

    /// Counts down and goes on upwards after that.
    private init(planned: Int, elapsed: TimeInterval, since start: Date) {
        let left = Double(planned) * 60 - elapsed
        let reading = PlannedTime.reading(left: left)
        let isOver = left <= 0.01
        self.init(
            value: reading.value,
            unit: reading.unit,
            caption: !isOver ? "Verbleibend" : reading.value == "0" ? "Geplante Zeit erreicht" : "Zusätzlich"
        )
        self.isOver = isOver
        end = start.addingTimeInterval(TimeInterval(planned) * 60)
        progress = planned > 0 ? min(1, max(0, elapsed / (Double(planned) * 60))) : 1
    }

    /// "24:17", from one hour on "1:00:00".
    static func stopwatch(_ elapsed: TimeInterval) -> String {
        MeasuredTime.text(elapsed)
    }

    /// "50 s", "12 min 50 s", "1 h 10 min": full units only, and no seconds from one hour on.
    static func duration(_ elapsed: TimeInterval) -> String {
        // Forgives rounding of dates, like the stopwatch.
        let total = max(0, Int((elapsed + 0.01).rounded(.down)))
        let parts = total < 3600 ? [(total / 60, "min"), (total % 60, "s")] : [(total / 3600, "h"), (total / 60 % 60, "min")]
        let text = parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " ")
        return text.isEmpty ? "0 s" : text
    }

    /// "bis 10:30"
    var endText: String? {
        end.map { "\(isOver ? "geplant bis" : "bis") \(Self.clock($0))" }
    }

    private static let timeStyle = Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)

    /// "10:30"
    static func clock(_ date: Date) -> String { date.formatted(timeStyle) }

    var spoken: String {
        if let unit { return "\(value) \(unit == "s" ? "Sekunden" : "Minuten"), \(caption)" }
        let parts = value.split(separator: ":").compactMap { Int($0) }
        guard parts.count > 1 else { return value }
        let names = ["Stunden", "Minuten", "Sekunden"].suffix(parts.count)
        return zip(parts, names).map { "\($0) \($1)" }.joined(separator: " ") + ", \(caption)"
    }
}

/// Redraws its content while time passes. The time itself always comes from the run.
struct RunTimeView<Content: View>: View {
    let runs: RunStore
    let run: DayRun
    @ViewBuilder let content: (RunReading) -> Content

    var body: some View {
        TimelineView(.periodic(from: runs.deviceTime(at: secondsStart), by: run.isMeasuring ? 1 : 3600)) { context in
            content(RunReading(run, at: runs.time(at: context.date)))
        }
    }

    /// Lets the display change exactly when a second is full, also after an interruption.
    private var secondsStart: Date {
        switch run.phase {
        case .active(_, let watch): (watch.runningSince ?? watch.startedAt).addingTimeInterval(-watch.recorded)
        case .pause(_, let since): since
        case .ready, .finished: run.changedAt
        }
    }
}

// MARK: - Identity of a phase

extension DayRun {
    var tint: Color { currentBlock?.kind.tint ?? .indigo }

    /// The block or pause that is shown. Its texts give way to the next one's instead of mixing with them.
    var placeID: String {
        switch phase {
        case .ready(let id), .active(let id, _): "block-\(id)"
        case .pause(let id, _): "pause-\(id)"
        case .finished: "finished"
        }
    }

    /// Changes with what the line below the time says.
    var captionID: String { "\(placeID)-\(isActive)-\(isMeasuring)" }

    var symbol: String {
        switch phase {
        case .ready, .active: currentBlock?.kind.symbol ?? BlockKind.productive.symbol
        case .pause: "pause"
        case .finished: "checkmark"
        }
    }
}

extension LibraryStore {
    /// The activity under its present name, otherwise the kind of block.
    func title(of block: ActivityBlock) -> String {
        block.activity.map { current($0).name } ?? block.kind.title
    }

    func title(of run: DayRun) -> String {
        switch run.phase {
        case .ready, .active: run.currentBlock.map { title(of: $0) } ?? ""
        case .pause: "Pause"
        case .finished: "Tag abgeschlossen"
        }
    }
}

extension DayRun.Step {
    func title(for block: ActivityBlock?) -> String {
        switch self {
        case .start: "Block starten"
        case .stop: "Zeit stoppen"
        case .resume: "Fortsetzen"
        case .finish: block?.kind == .sport ? "Sport beenden" : "Block beenden"
        case .endPause: "Pause beenden"
        }
    }

    func symbol(for block: ActivityBlock?) -> String {
        switch self {
        case .start, .resume: "play.fill"
        case .stop, .endPause: "stop.fill"
        case .finish: block?.kind == .sport ? "checkmark" : "stop.fill"
        }
    }

    /// Ending a running block stays in the background, everything else invites.
    func isProminent(for block: ActivityBlock?) -> Bool {
        switch self {
        case .start, .endPause: true
        case .finish: block?.kind == .sport
        case .stop, .resume: false
        }
    }
}

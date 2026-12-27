import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PersonalOSWidgets: WidgetBundle {
    var body: some Widget { DayActivityWidget() }
}

struct DayActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DayActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .widgetURL(DayActivityLink.current)
                .environment(\.locale, Locale(identifier: "de_DE"))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: state.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(state.tint)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimeText(state: state)
                        .font(.title3.weight(.semibold))
                        .padding(.trailing, 4)
                        .environment(\.locale, Locale(identifier: "de_DE"))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(state.islandTitle).font(.headline)
                            Text(state.phase == .ready ? "Als Nächstes" : state.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        PlannedProgress(state: state)
                        ActionRow(state: state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.symbol).foregroundStyle(state.tint)
            } compactTrailing: {
                CompactTime(state: state)
                    .font(.subheadline.weight(.semibold))
            } minimal: {
                Image(systemName: state.symbol).foregroundStyle(state.tint)
            }
            .widgetURL(DayActivityLink.current)
            .keylineTint(state.tint)
        }
    }
}

private struct LockScreenView: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: state.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(state.tint)
                    .frame(width: 36, height: 36)
                    .background(state.tint.opacity(0.18), in: .rect(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.label).font(.caption).foregroundStyle(.secondary)
                    Text(state.title).font(.headline)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                TimeText(state: state).font(.title2.weight(.semibold))
            }
            Text(state.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            PlannedProgress(state: state)
            ActionRow(state: state)
        }
        .padding(16)
    }
}

// MARK: - Parts

/// Every time runs by itself: the system draws it from points in time, without updates from the app.
private struct TimeText: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        content
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.trailing)
    }

    /// Minutes shorten to "18 min" where "18 Minuten" has no room.
    @ViewBuilder
    private var content: some View {
        switch state.phase {
        case .ready:
            if let minutes = state.minutes { Text("\(minutes) min") }
        case .focus, .pause:
            if let end = state.end {
                if state.isOver {
                    Text(.currentDate, format: .offset(to: end, allowedFields: [.minute], maxFieldCount: 1, sign: .always()))
                        .textVariant(.sizeDependent)
                } else {
                    // Like the app: the last minute still counts as one.
                    Text(.currentDate, format: .offset(to: end.addingTimeInterval(59), allowedFields: [.minute], maxFieldCount: 1, sign: .never))
                        .textVariant(.sizeDependent)
                }
            } else if let start = state.start {
                Text(timerInterval: start...start.addingTimeInterval(172_800), countsDown: false)
            }
        case .sport:
            if let start = state.start {
                Text(timerInterval: start...start.addingTimeInterval(172_800), countsDown: false)
            }
        case .stopped:
            Text(MeasuredTime.text(state.recorded))
        }
    }
}

/// Beside the camera there is only room for digits. The system writes minutes out ("18 Minuten"),
/// which would stretch the island, so time runs as "17:32" here.
private struct CompactTime: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        content
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.trailing)
    }

    @ViewBuilder
    private var content: some View {
        if state.phase == .focus || state.phase == .pause, let start = state.start, let end = state.end, start < end {
            if state.isOver {
                Text("+\(Text(timerInterval: end...end.addingTimeInterval(172_800), countsDown: false))")
                    .frame(maxWidth: 52)
            } else {
                // A running time claims all the width it can get.
                Text(timerInterval: start...end, countsDown: true)
                    .frame(maxWidth: end.timeIntervalSince(start) >= 3600 ? 58 : 44)
            }
        } else if state.phase == .stopped || state.phase == .ready {
            TimeText(state: state)
        } else {
            TimeText(state: state).frame(maxWidth: 58)
        }
    }
}

private struct PlannedProgress: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        if state.phase == .focus || state.phase == .pause, let start = state.start, let end = state.end, start < end {
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(state.tint)
        }
    }
}

private struct ActionRow: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            switch state.phase {
            case .ready:
                // Starting stays a tap of its own in the app.
                Link(destination: DayActivityLink.current) { ActionLabel("Zum Block", isStrong: true, tint: state.tint) }
            case .focus:
                button(.finish, "Block beenden")
            case .sport:
                button(.stop, "Zeit stoppen")
            case .stopped:
                button(.resume, "Fortsetzen")
                button(.finish, "Sport beenden", isStrong: true)
            case .pause:
                button(.endPause, "Pause beenden")
            }
        }
    }

    private func button(_ step: DayActivityStep, _ title: String, isStrong: Bool = false) -> some View {
        Button(intent: TakeStepIntent(step, token: state.token)) {
            ActionLabel(title, isStrong: isStrong, tint: state.tint)
        }
        .buttonStyle(.plain)
    }
}

private struct ActionLabel: View {
    let title: String
    let isStrong: Bool
    let tint: Color

    init(_ title: String, isStrong: Bool, tint: Color) {
        self.title = title
        self.isStrong = isStrong
        self.tint = tint
    }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(isStrong ? AnyShapeStyle(tint.opacity(0.4)) : AnyShapeStyle(.fill.secondary), in: .rect(cornerRadius: 13, style: .continuous))
    }
}

// MARK: - Texts

private extension DayActivityAttributes.ContentState {
    var isOver: Bool { end.map { $0 <= .now } ?? false }

    var tint: Color { isSport ? .green : .indigo }

    var symbol: String {
        switch phase {
        case .pause, .stopped: "pause.fill"
        case .ready, .focus, .sport: isSport ? "figure.run" : "target"
        }
    }

    /// The kind of thing on the lock screen.
    var label: String {
        switch phase {
        case .ready: "Als Nächstes"
        case .focus: "Fokus"
        case .sport, .stopped: "Sport"
        case .pause: "Pause"
        }
    }

    var islandTitle: String { phase == .ready ? "\(title) ist bereit" : title }

    var detail: String {
        switch phase {
        case .ready: "Bereit zum Start"
        case .focus:
            end.map { isOver ? "Geplante Zeit erreicht" : "Voraussichtlich bis \($0.formatted(Self.clock))" } ?? "Verstrichen"
        case .sport: "Verstrichen"
        case .stopped: "Zeit gestoppt"
        case .pause: next.map { "Danach · \($0)" } ?? "Danach ist der Tag geschafft"
        }
    }

    private static var clock: Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }
}

// MARK: - Previews

#Preview("Sperrbildschirm", as: .content, using: DayActivityAttributes(runID: UUID())) {
    DayActivityWidget()
} contentStates: {
    DayActivityAttributes.ContentState(phase: .focus, title: "Lernen", isSport: false, start: .now.addingTimeInterval(-420), end: .now.addingTimeInterval(1080), token: "")
    DayActivityAttributes.ContentState(phase: .pause, title: "Kurze Pause", isSport: false, next: "Programmieren", start: .now, end: .now.addingTimeInterval(180), token: "")
    DayActivityAttributes.ContentState(phase: .ready, title: "Programmieren", isSport: false, minutes: 45, token: "")
    DayActivityAttributes.ContentState(phase: .sport, title: "Krafttraining", isSport: true, start: .now.addingTimeInterval(-757), token: "")
    DayActivityAttributes.ContentState(phase: .stopped, title: "Krafttraining", isSport: true, recorded: 757, token: "")
}

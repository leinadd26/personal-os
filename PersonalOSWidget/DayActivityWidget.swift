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
            LockScreenView(state: context.state, isStale: context.isStale)
                .widgetURL(DayActivityLink.current)
                // The system limits the height. Up to here everything has room.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } dynamicIsland: { context in
            let state = context.state
            let isStale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StateSymbol(state: state)
                        .font(.title2.weight(.medium))
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimeText(state: state, isStale: isStale)
                        .font(.title2.weight(.semibold))
                        .padding(.trailing, 6)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        IslandDetails(state: state, isStale: isStale).padding(.horizontal, 6)
                        ActionRow(state: state)
                    }
                    .padding(.bottom, 2)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                }
            } compactLeading: {
                StateSymbol(state: state).font(.subheadline.weight(.semibold))
            } compactTrailing: {
                TimeText(state: state, isStale: isStale, isCompact: true)
                    .font(.subheadline.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.large)
            } minimal: {
                StateSymbol(state: state).font(.subheadline.weight(.semibold))
            }
            .widgetURL(DayActivityLink.current)
            .keylineTint(state.tint)
        }
    }
}

private struct LockScreenView: View {
    let state: DayActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 11) {
                StateSymbol(state: state).font(.title2.weight(.medium))
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title).font(.headline)
                    Text(state.detail(isStale: isStale)).font(.subheadline).foregroundStyle(.primary.opacity(0.78))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                TimeText(state: state, isStale: isStale)
                    .font(.title2.weight(.semibold))
                    .layoutPriority(1)
            }
            .padding(.horizontal, 4)
            PlannedProgress(state: state).padding(.horizontal, 4)
            ActionRow(state: state)
        }
        .contentTransition(.identity)
        .padding(14)
        .environment(\.colorScheme, reducesTransparency ? colorScheme : .dark)
        // Lets the system's glass through, a little darker so that white text stays readable on any
        // picture. Without a color the system draws its own, nearly solid surface.
        .activityBackgroundTint(reducesTransparency ? nil : .black.opacity(0.35))
    }
}

// MARK: - Parts

private struct StateSymbol: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        Group {
            if state.phase == .stopped {
                // Takes the size of the system's own stopwatch.
                Image(systemName: "stopwatch").hidden().overlay { StoppedWatch().scaledToFit() }
            } else {
                Image(systemName: state.systemSymbol)
            }
        }
        .foregroundStyle(state.tint)
        .transition(.identity)
        .accessibilityLabel(state.symbolLabel)
    }
}

/// A stopwatch with a pause sign. The system has no symbol for that.
private struct StoppedWatch: View {
    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 24
            Path { path in
                path.addEllipse(in: CGRect(x: 3.5, y: 5, width: 17, height: 17))
                for (from, to) in [((10, 1.5), (14, 1.5)), ((12, 1.5), (12, 5)), ((18.4, 6.6), (20, 5)), ((10, 11), (10, 16)), ((14, 11), (14, 16))] as [((Double, Double), (Double, Double))] {
                    path.move(to: CGPoint(x: from.0, y: from.1))
                    path.addLine(to: CGPoint(x: to.0, y: to.1))
                }
            }
            .applying(CGAffineTransform(scaleX: unit, y: unit))
            .stroke(style: StrokeStyle(lineWidth: 2.1 * unit, lineCap: .round))
            .frame(width: 24 * unit, height: 24 * unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Name, status and progress. The two texts share a line. Where they don't fit even a little smaller,
/// the status moves below and takes the place of the progress, because the island cannot grow further
/// and the action has to stay whole.
private struct IslandDetails: View {
    let state: DayActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            oneLine(title: .headline, detail: .subheadline)
            oneLine(title: .subheadline.weight(.semibold), detail: .footnote)
            VStack(alignment: .leading, spacing: 0) {
                title.font(.headline)
                detail.font(.subheadline)
            }
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lineLimit(1)
        .contentTransition(.identity)
        .transition(.identity)
    }

    private func oneLine(title titleFont: Font, detail detailFont: Font) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                title.font(titleFont)
                Spacer(minLength: 0)
                detail.font(detailFont)
            }
            PlannedProgress(state: state)
        }
    }

    private var title: some View { Text(state.title) }
    private var detail: some View { Text(state.detail(isStale: isStale)).foregroundStyle(.secondary) }
}

/// Every time runs by itself: the system draws it from points in time, without updates from the app.
/// A running text would claim all the width there is, so the widest text it can become reserves the room.
private struct TimeText: View {
    let state: DayActivityAttributes.ContentState
    let isStale: Bool
    var isCompact = false

    var body: some View {
        if let widest {
            Text(widest)
                .hidden()
                .overlay(alignment: .trailing) {
                    time.minimumScaleFactor(0.6).multilineTextAlignment(.trailing)
                }
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                // Text prefers this over the language of the format.
                .environment(\.locale, Self.english)
                .contentTransition(.identity)
                .transition(.identity)
        } else if isCompact {
            Text("Bereit").fixedSize()
        }
    }

    private var widest: String? {
        switch state.phase {
        case .ready:
            return state.minutes.map { "\($0) min" }
        case .focus, .pause:
            guard let end = state.end else { return nil }
            let minutes = Int(abs(end.timeIntervalSinceNow) / 60) + 1
            let digits = String(repeating: "0", count: max(state.isOver(isStale) ? 2 : 1, String(minutes).count))
            return "\(state.isOver(isStale) ? "+" : "")\(digits) min"
        case .sport:
            return switch hours { case 0: "00:00"; case ..<10: "0:00:00"; default: "00:00:00" }
        case .stopped:
            return MeasuredTime.text(state.recorded)
        }
    }

    /// The redraw at a full hour may come a moment early.
    private var hours: Int {
        state.start.map { Int((Date.now.timeIntervalSince($0) + (isStale ? 2 : 0)) / 3600) } ?? 0
    }

    @ViewBuilder
    private var time: some View {
        switch state.phase {
        case .ready:
            Text(widest ?? "")
        case .focus, .pause:
            if let end = state.end {
                if state.isOver(isStale) {
                    Text("+\(Text(.dateRange(startingAt: end), format: Self.minutes))")
                } else {
                    // Like in the app, a minute that has begun still counts.
                    Text(.dateRange(endingAt: end.addingTimeInterval(59)), format: Self.minutes)
                }
            }
        case .sport:
            if let start = state.start {
                Text(.durationOffset(to: start), format: hours == 0
                    ? Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: 2))
                    : Duration.TimeFormatStyle(pattern: .hourMinuteSecond))
            }
        case .stopped:
            Text(MeasuredTime.text(state.recorded))
        }
    }

    /// "25 min". German would write "25 Min." or even "25 Minuten", which the app does nowhere.
    private static let minutes = Date.ComponentsFormatStyle(style: .abbreviated, locale: english, fields: [.minute])
    private static let english = Locale(identifier: "en_US")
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
            if state.phase == .ready {
                // Starting stays a tap of its own in the app.
                Link(destination: DayActivityLink.current) { ActionLabel("Zum Block", tint: state.tint) }
                    .transition(.identity)
            } else {
                ForEach(state.actions, id: \.step) { action in
                    Button(intent: TakeStepIntent(action.step, token: state.token)) {
                        ActionLabel(action.title, tint: action.isStrong ? state.tint : nil)
                    }
                    // The old label is gone before the new ones appear, so they never overlap.
                    .transition(.identity)
                }
            }
        }
        .buttonStyle(.plain)
        .contentTransition(.identity)
        .animation(nil, value: state)
    }
}

/// A capsule of its own for every action, with a fine light edge like glass.
private struct ActionLabel: View {
    let title: String
    /// Set for the action that leads on.
    let tint: Color?

    init(_ title: String, tint: Color?) {
        self.title = title
        self.tint = tint
    }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(tint.map { AnyShapeStyle($0.opacity(0.32)) } ?? AnyShapeStyle(.primary.opacity(0.14)), in: .capsule)
            .overlay { Capsule().strokeBorder(.linearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7) }
            .contentShape(.capsule)
    }
}

// MARK: - Texts

private extension DayActivityAttributes.ContentState {
    struct Action {
        let step: DayActivityStep
        let title: String
        var isStrong = false
    }

    var actions: [Action] {
        switch phase {
        case .ready: []
        case .focus: [Action(step: .finish, title: "Block beenden")]
        case .sport: [Action(step: .stop, title: "Zeit stoppen")]
        case .stopped: [Action(step: .resume, title: "Fortsetzen"), Action(step: .finish, title: "Sport beenden", isStrong: true)]
        case .pause: [Action(step: .endPause, title: "Pause beenden")]
        }
    }

    /// The system draws again when the planned time is over, perhaps a moment early.
    func isOver(_ isStale: Bool) -> Bool {
        guard phase == .focus || phase == .pause, let end else { return false }
        return isStale || end <= .now
    }

    /// A little lighter than in the app, to stand out on black and on glass.
    var tint: Color { (isSport ? Color.green : .indigo).mix(with: .white, by: 0.22) }

    var systemSymbol: String {
        switch phase {
        case .ready: "play.circle"
        case .focus: "target"
        case .pause: "cup.and.saucer"
        case .sport: symbol ?? "figure.run"
        case .stopped: "stopwatch"
        }
    }

    var symbolLabel: String {
        switch phase {
        case .ready: "Bereit"
        case .focus: "Fokus"
        case .pause: "Pause"
        case .sport: "Sport läuft"
        case .stopped: "Zeit gestoppt"
        }
    }

    func detail(isStale: Bool) -> String {
        switch phase {
        case .ready: "Bereit"
        case .focus: isOver(isStale) ? "Über Plan" : end.map { "Bis \($0.formatted(Self.clock))" } ?? ""
        case .pause: next.map { "Danach \($0)" } ?? ""
        case .sport: "Stoppuhr"
        case .stopped: "Zeit gestoppt"
        }
    }

    private static var clock: Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }
}

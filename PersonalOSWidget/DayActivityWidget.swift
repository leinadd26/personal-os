import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PersonalOSWidgets: WidgetBundle {
    var body: some Widget {
        DayActivityWidget()
        NewTodoControl()
        TodoWidget()
    }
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
                    Text(state.title).font(.headline).takesTurns(state.title)
                    DetailText(state: state, isStale: isStale, alignment: .leading).font(.subheadline).foregroundStyle(.primary.opacity(0.78))
                        .takesTurns("\(state.title)-\(state.phase)")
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
        .animation(.step, value: state)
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
        ZStack {
            Group {
                if state.phase == .stopped {
                    // Takes the size of the system's own stopwatch.
                    Image(systemName: "stopwatch").hidden().overlay { StoppedWatch().scaledToFit() }
                } else {
                    Image(systemName: state.systemSymbol)
                }
            }
            .foregroundStyle(state.tint)
            .takesTurns("\(state.phase)-\(state.systemSymbol)")
        }
        .animation(.step, value: state)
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
        // As one piece, because another name may also need another arrangement.
        .takesTurns("\(state.title)-\(state.phase)")
        .animation(.step, value: state)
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
    private var detail: some View { DetailText(state: state, isStale: isStale, alignment: .trailing).foregroundStyle(.secondary) }
}

/// Every time runs by itself: the system draws it from points in time, without updates from the app.
/// What counts down is always `Text(timerInterval:)`. `Text(.dateRange(endingAt:))` looks the same when
/// it is drawn, but the system never moves it on: it kept showing the planned minutes.
/// A running text would claim all the width there is, so the widest text it can become reserves the room.
private struct TimeText: View {
    let state: DayActivityAttributes.ContentState
    let isStale: Bool
    var isCompact = false
    /// On the dimmed screen the system replaces the seconds by dashes.
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        ZStack(alignment: .trailing) { content }
            .animation(.step, value: state)
    }

    @ViewBuilder
    private var content: some View {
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
                // Digits that roll one by one would show wrong times in between, such as 24:59 after 24:00.
                .contentTransition(.identity)
                // The late redraw after the end of the plan shows nothing new, so it takes no turn.
                .takesTurns("\(state.phase)-\(state.phase == .sport ? "" : state.token)")
        } else if isCompact {
            Text("Bereit").fixedSize().takesTurns("ready")
        }
    }

    private var widest: String? {
        switch state.phase {
        case .ready:
            return state.minutes.map { "\($0) min" }
        case .focus, .pause:
            guard let end = state.end else { return nil }
            let left = end.timeIntervalSinceNow
            if state.isOver {
                return "+\(String(repeating: "0", count: max(2, String(Int(-left / 60)).count))):00"
            }
            // Followed by "+0:00", which is not wider.
            return left > DayActivityAttributes.ContentState.secondsPart && !isStale ? "\(String(repeating: "0", count: minuteDigits(to: end))) min" : "+0:00"
        case .sport:
            return switch hours { case 0: "00:00"; case ..<10: "0:00:00"; default: "00:00:00" }
        case .stopped:
            return MeasuredTime.text(state.recorded)
        }
    }

    private var isNearEnd: Bool { isStale || state.isNearEnd(at: .now) }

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
                if state.isOver {
                    extra(since: end)
                } else if isNearEnd {
                    // "0:--" says more than "-- s".
                    if isDimmed { minutesAndSeconds(to: end) } else { lastMinutes(to: end) }
                } else {
                    countdown(to: end)
                }
            }
        case .sport:
            if let start = state.start {
                // Only full seconds count, as in the stopped time. By default the format rounds to the
                // nearest one: it was up to half a second ahead and seemed to jump back on stopping.
                Text(.durationOffset(to: start), format: hours == 0
                    ? Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: 2, roundFractionalSeconds: .down))
                    : Duration.TimeFormatStyle(pattern: .hourMinuteSecond(padHourToLength: 1, roundFractionalSeconds: .down)))
            }
        case .stopped:
            Text(MeasuredTime.text(state.recorded))
        }
    }

    /// Far from the end. Should the system never draw again, the time still runs on correctly, only
    /// with "0:59" instead of "59 s".
    private func countdown(to end: Date) -> some View {
        let seconds = end - DayActivityAttributes.ContentState.secondsPart
        return ZStack(alignment: .trailing) {
            if seconds > .now { minutesLeft(to: end).shown(until: seconds).accessibilityHidden(true) }
            minutesAndSeconds(to: end).shown(from: seconds)
        }
    }

    private func minutesAndSeconds(to end: Date) -> some View {
        ZStack(alignment: .trailing) {
            timer(to: end).shown(until: end + 1)
            extra(since: end).shown(from: end + 1).accessibilityHidden(true)
        }
    }

    private func timer(to end: Date) -> Text {
        Text(timerInterval: min(state.start ?? .now, end - 1)...end, countsDown: true, showsHours: false)
    }

    /// "67 min". No format of the system counts minutes alone and keeps running outside of the app, so
    /// this shows only the front of "67:42". A minute that has begun still counts, hence the 59 seconds.
    private func minutesLeft(to end: Date) -> some View {
        let digits = String(repeating: "0", count: minuteDigits(to: end))
        return HStack(spacing: 0) {
            Text(digits)
                .hidden()
                .overlay(alignment: .leading) {
                    // The seconds have a fixed width. So they stay outside also when a digit drops away.
                    Text("\(digits):00")
                        .hidden()
                        .fixedSize()
                        .overlay(alignment: .trailing) {
                            timer(to: end + 59)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 160, alignment: .trailing)
                        }
                }
                .clipped()
            Text(" min")
        }
        // Two texts can be a hair wider than the one that reserves the room. Never "7…" for that.
        .fixedSize()
    }

    private func minuteDigits(to end: Date) -> Int {
        String(Int((end.timeIntervalSinceNow / 60).rounded(.up))).count
    }

    /// The same reading as in the app (`PlannedTime`), also in the last minute. All formats run from the
    /// start, and each shows only while it is its turn.
    private func lastMinutes(to end: Date) -> some View {
        let last = end - 59
        return ZStack(alignment: .trailing) {
            if last > .now { timer(to: end).shown(until: last) }
            if end - 9 > .now {
                lastSeconds(to: end, digits: "00").shown(from: last, until: end - 9).accessibilityHidden(true)
            }
            lastSeconds(to: end, digits: "0").shown(from: end - 9, until: end + 1).accessibilityHidden(true)
            extra(since: end).shown(from: end + 1).accessibilityHidden(true)
        }
    }

    /// "59 s" and "9 s". No format of the system counts seconds alone and keeps running, so this
    /// shows only the last digits of "0:59".
    private func lastSeconds(to end: Date, digits: String) -> some View {
        HStack(spacing: 0) {
            Text(digits)
                .hidden()
                .overlay(alignment: .trailing) {
                    timer(to: end)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90, alignment: .trailing)
                }
                .clipped()
            Text(" s")
        }
        .fixedSize()
    }

    private func extra(since end: Date) -> some View {
        Text("+\(Text(.durationOffset(to: end), format: Self.extraTime))")
    }

    private static let extraTime = Duration.TimeFormatStyle(pattern: .minuteSecond(padMinuteToLength: 1, roundFractionalSeconds: .down))
    private static let english = Locale(identifier: "en_US")
}

/// Shows something from or until a point in time without another drawing. The system redraws a Live
/// Activity up to half a minute late while the app sleeps, but it always moves progress lines on time.
/// So such a line serves as a mask: empty it hides the content, full it shows all of it.
private struct Gate: ViewModifier {
    let time: Date
    let opens: Bool

    func body(content: Content) -> some View {
        // Three times, because an empty line still lets a fifth through. Once more than the eye needs
        // on a bright screen, but the island is black.
        content.mask { line }.mask { line }.mask { line }
    }

    private var line: some View {
        ProgressView(timerInterval: time...(time + 0.1), countsDown: !opens) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear)
            .tint(.white)
            .scaleEffect(x: 1.3, y: 16)
    }
}

private extension View {
    @ViewBuilder
    func shown(from start: Date? = nil, until end: Date? = nil) -> some View {
        switch (start.flatMap { $0 > .now ? $0 : nil }, end) {
        case (let start?, let end?): modifier(Gate(time: start, opens: true)).modifier(Gate(time: end, opens: false))
        case (let start?, nil): modifier(Gate(time: start, opens: true))
        case (nil, let end?): modifier(Gate(time: end, opens: false))
        case (nil, nil): self
        }
    }
}

/// The second line of every state. "Bis 10:30" becomes "Über Plan" at exactly that time.
private struct DetailText: View {
    let state: DayActivityAttributes.ContentState
    let isStale: Bool
    let alignment: Alignment

    var body: some View {
        if state.phase == .focus, let end = state.end, !state.isOver, isStale || state.isNearEnd(at: .now) {
            ZStack(alignment: alignment) {
                Text(state.detail(isOver: false)).shown(until: end + 1)
                Text(state.detail(isOver: true)).shown(from: end + 1).accessibilityHidden(true)
            }
        } else {
            Text(state.detail(isOver: state.isOver))
        }
    }
}

private struct PlannedProgress: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        if state.phase == .focus || state.phase == .pause, let start = state.start, let end = state.end, start < end {
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(state.tint)
                // A new line instead of the old one running back.
                .takesTurns("\(start)")
        }
    }
}

/// The capsules stay while their labels change. The one on the right always leads on; "Fortsetzen"
/// joins it from the left, so one action becomes two and back without a gap in between.
private struct ActionRow: View {
    let state: DayActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            if let action = state.sideAction {
                ActionCapsule(tint: nil) { button(action) }.transition(.turn)
            }
            ActionCapsule(tint: state.isMainStrong ? state.tint : nil) {
                if let action = state.mainAction {
                    button(action)
                } else {
                    // Starting stays a tap of its own in the app.
                    Link(destination: DayActivityLink.current) { ActionLabel("Zum Block") }.takesTurns("open")
                }
            }
        }
        .buttonStyle(.plain)
        .animation(.step, value: state)
    }

    /// A toggle, because the system shows its other state right at the touch, before the app has even
    /// been woken. A button would look untouched until the step has been taken.
    private func button(_ action: DayActivityAttributes.ContentState.Action) -> some View {
        Toggle(isOn: false, intent: TakeStepIntent(action.step, token: state.token)) { ActionLabel(action.title) }
            .toggleStyle(StepStyle())
            .accessibilityRemoveTraits(.isToggle)
            .accessibilityAddTraits(.isButton)
            // Also a refused tap needs a fresh one.
            .takesTurns("\(action.title)-\(state.refusals ?? 0)")
    }
}

private struct StepStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isOn ? 0.4 : 1)
    }
}

/// With a fine light edge like glass.
private struct ActionCapsule<Content: View>: View {
    /// Set for the action that leads on.
    let tint: Color?
    @ViewBuilder let content: Content

    var body: some View {
        ZStack { content }
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(tint?.opacity(0.32) ?? .primary.opacity(0.14), in: .capsule)
            .overlay { Capsule().strokeBorder(.linearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7).allowsHitTesting(false) }
    }
}

/// Fills its capsule, so that all of it can be tapped.
private struct ActionLabel: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 42)
            .contentShape(.capsule)
    }
}

// MARK: - Motion

private extension Animation {
    /// One short movement for every part, so that symbol, texts, time and actions change together
    /// although the system animates each region of the island by itself.
    static let step = Animation.smooth(duration: 0.28)
}

private extension AnyTransition {
    /// The old one leaves at once and the new one fades in. So the two are never on top of each other,
    /// also when the system starts a little late with one of the regions.
    static var turn: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.22)), removal: .identity)
    }
}

private extension View {
    func takesTurns(_ id: String) -> some View { self.id(id).transition(.turn) }
}

// MARK: - Texts

private extension DayActivityAttributes.ContentState {
    struct Action {
        let step: DayActivityStep
        let title: String
    }

    /// `nil` while the next block waits, which only the app starts.
    var mainAction: Action? {
        switch phase {
        case .ready: nil
        case .focus: Action(step: .finish, title: "Block beenden")
        case .sport: Action(step: .stop, title: "Zeit stoppen")
        case .stopped: Action(step: .finish, title: "Sport beenden")
        case .pause: Action(step: .endPause, title: "Pause beenden")
        }
    }

    var sideAction: Action? {
        phase == .stopped ? Action(step: .resume, title: "Fortsetzen") : nil
    }

    var isMainStrong: Bool { phase == .ready || phase == .stopped }

    /// The system draws again when the planned time is over, perhaps a moment early.
    var isOver: Bool {
        guard phase == .focus || phase == .pause, let end else { return false }
        return end <= .now + 1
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

    func detail(isOver: Bool) -> String {
        switch phase {
        case .ready: "Bereit"
        case .focus: isOver ? "Über Plan" : end.map { "Bis \($0.formatted(Self.clock))" } ?? ""
        case .pause: next.map { "Danach \($0)" } ?? ""
        case .sport: "Stoppuhr"
        case .stopped: "Zeit gestoppt"
        }
    }

    private static var clock: Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }
}

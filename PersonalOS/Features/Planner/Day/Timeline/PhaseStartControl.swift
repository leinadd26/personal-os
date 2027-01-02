import SwiftUI

/// What an anchor's time depends on: "Frühestens 12:15 · 45 min frei", or that the wish cannot be kept.
struct PhaseHint: Equatable {
    let text: String
    let isMoved: Bool

    /// `nil` if the time speaks for itself. The overview only mentions what matters on the day.
    init?(_ phase: DayForecast.Phase, in forecast: DayForecast, isEditing: Bool) {
        guard !phase.isPast, let wish = phase.wish, let start = phase.start else { return nil }
        isMoved = phase.isMoved
        let free = phase.freeMinutes > 0 ? "\(DayForecast.duration(phase.freeMinutes)) frei" : nil
        if phase.isMoved {
            text = "Auf \(forecast.clock(start)) verschoben · Wunschzeit \(forecast.clock(wish))"
        } else if isEditing, let earliest = phase.earliest {
            text = ["Frühestens \(forecast.clock(earliest))", free].compactMap(\.self).joined(separator: " · ")
        } else if let free {
            text = free
        } else {
            return nil
        }
    }
}

/// When the phase after an anchor starts. Shows the forecast, tapping chooses the wish.
struct PhaseStartControl: View {
    let phase: DayForecast.Phase
    let forecast: DayForecast
    let anchorName: String
    /// Nothing comes before it, so nothing limits it either.
    let isFirst: Bool
    let isEditing: Bool
    let onChoose: (PhaseStart?) -> Void

    @State private var isChoosing = false

    var body: some View {
        if let text {
            // The same label in both states, so it glides instead of being swapped for a copy.
            Text(text)
                .font(.body.weight(phase.wish == nil ? .regular : .semibold))
                .monospacedDigit()
                .foregroundStyle(style)
                .lineLimit(1)
                .contentTransition(.numericText())
                .padding(.horizontal, isEditing ? 14 : 4)
                .frame(minHeight: 36)
                .background(Color.accentColor.opacity(isEditing ? 0.1 : 0), in: .capsule)
                .accessibilityHidden(isEditing)
                .accessibilityLabel(shown.map { "Beginn \(forecast.spoken($0))" } ?? text)
                .accessibilityIdentifier("phase-time")
                .overlay {
                    if isEditing { button }
                }
                .transition(.opacity)
                .onChange(of: isEditing) { _, editing in
                    if !editing { isChoosing = false }
                }
        }
    }

    /// Once the phase has begun, editing is only about the wish.
    private var shown: Date? {
        phase.isPast && isEditing ? phase.wish ?? phase.start : phase.start ?? phase.wish
    }

    private var text: String? {
        guard let shown else { return isEditing ? "Startzeit" : nil }
        // Without a wish the blocks below already say when.
        guard phase.wish != nil else { return isEditing ? "ab \(forecast.clock(shown))" : nil }
        return forecast.clock(shown)
    }

    private var style: AnyShapeStyle {
        // Also the empty field: on the tinted capsule anything weaker is hard to read in the dark.
        if phase.wish == nil { return AnyShapeStyle(.secondary) }
        return isEditing ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.chosenValue)
    }

    private var button: some View {
        Button { isChoosing = true } label: {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .hoverEffect(.highlight)
        .accessibilityLabel("Startzeit nach \(anchorName)")
        .accessibilityValue(shown.map { forecast.spoken($0) } ?? "Nicht gewählt")
        .accessibilityIdentifier("phase-start")
        // Beside the timeline, so that the plan stays in view.
        .popover(isPresented: $isChoosing, arrowEdge: .trailing) {
            PhaseStartPicker(phase: phase, forecast: forecast, isFirst: isFirst) { start in
                isChoosing = false
                onChoose(start)
            }
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// Hours and minutes on two wheels. The hours go on after midnight, and nothing before the end of the
/// previous phase can be chosen. Only "Übernehmen" makes it the new wish.
struct PhaseStartPicker: View {
    let phase: DayForecast.Phase
    let forecast: DayForecast
    let isFirst: Bool
    let onChoose: (PhaseStart?) -> Void

    @State private var hour: Int
    @State private var minute: Int
    private let minutes: [Int]
    private let latest: Int

    init(phase: DayForecast.Phase, forecast: DayForecast, isFirst: Bool, onChoose: @escaping (PhaseStart?) -> Void) {
        self.phase = phase
        self.forecast = forecast
        self.isFirst = isFirst
        self.onChoose = onChoose
        let day = forecast.day, zone = forecast.timeZone
        let current = (phase.isPast ? phase.wish ?? phase.start : phase.start).map { PhaseStart($0, from: day, in: zone) }
        let start = current ?? PhaseStart(ClockTime(hour: isFirst ? 9 : 12, minute: 0))
        latest = start.hour
        _hour = State(initialValue: start.hour)
        _minute = State(initialValue: start.time.minute)
        // Steps of five, and the exact minutes it can depend on.
        let exact = [start.time.minute, phase.earliest.map { PhaseStart($0, from: day, in: zone).time.minute }].compactMap(\.self)
        minutes = Set(Array(stride(from: 0, to: 60, by: 5)) + exact).sorted()
    }

    private var earliest: PhaseStart? {
        phase.isPast ? nil : phase.earliest.map { PhaseStart($0, from: forecast.day, in: forecast.timeZone) }
    }

    private var hours: ClosedRange<Int> {
        guard let earliest else { return 0...max(isFirst ? 23 : 29, latest) }
        // Into the night, and always with some room.
        return earliest.hour...max(29, earliest.hour + 12, latest)
    }

    private var choice: PhaseStart { PhaseStart(ClockTime(hour: hour % 24, minute: minute), daysLater: hour / 24) }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                if phase.wish != nil {
                    Button("Entfernen") { onChoose(nil) }
                        .buttonStyle(.glass)
                        .accessibilityHint("Nimmt die Wunschzeit zurück")
                        .accessibilityIdentifier("phase-clear")
                }
                Spacer(minLength: 0)
                Button("Übernehmen") { onChoose(choice) }
                    .buttonStyle(.glassProminent)
                    .tint(.indigo)
                    .accessibilityIdentifier("phase-done")
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)

            HStack(spacing: 0) {
                Picker("Stunde", selection: $hour) {
                    ForEach(hours, id: \.self) { hour in
                        Text(String(format: "%02d", hour % 24) + (hour < 24 ? "" : " (+\(hour / 24))")).tag(hour)
                    }
                }
                .accessibilityIdentifier("phase-hour")
                Picker("Minute", selection: $minute) {
                    ForEach(minutes, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                }
                .accessibilityIdentifier("phase-minute")
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .monospacedDigit()
            .frame(height: 170)
            .clipped()

            Text(hint)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .animation(.planEdit, value: hint)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(minHeight: 18)
                .accessibilityIdentifier("phase-choice-hint")
        }
        .padding(16)
        .frame(width: 272)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Springs back like the system's own time wheel.
        .onChange(of: choice) { _, choice in
            guard let earliest, choice < earliest else { return }
            withAnimation { (hour, minute) = (earliest.hour, earliest.time.minute) }
        }
    }

    private var hint: String {
        guard let earliest, let limit = phase.earliest else { return "Nur zur Orientierung" }
        let chosen = choice.date(for: forecast.day, in: forecast.timeZone)
        let free = Int(chosen.timeIntervalSince(limit) / 60)
        let first = "Frühestens \(forecast.clock(limit))"
        return choice > earliest && free > 0 ? "\(first) · \(DayForecast.duration(free)) frei" : first
    }
}

#Preview("Startzeit wählen") {
    let plan = DayPlan.timed(), forecast = DayForecast(plan)
    PhaseStartPicker(phase: forecast.anchors[plan.items[3].id]!, forecast: forecast, isFirst: false) { _ in }
}

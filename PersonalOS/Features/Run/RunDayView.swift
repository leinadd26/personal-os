import SwiftUI

/// Upright: the current entry in front, the rest of the day below it, the past above it.
struct RunDayView: View {
    let runs: RunStore
    let run: DayRun
    let todos: TodoStore
    let desk: TodoDesk
    let onSettings: () -> Void

    /// The current entry has been scrolled away.
    @State private var isAway = false
    /// `nil` until it has been measured.
    @State private var pastHeight: CGFloat?
    @State private var cardHeight: CGFloat = 0
    @State private var settling: Task<Void, Never>?

    private let padding: CGFloat = 20

    var body: some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                header { withAnimation(.planEdit) { reader.scrollTo(ID.current, anchor: .top) } }
                GeometryReader { area in
                    ScrollView {
                        VStack(spacing: 0) {
                            RunTimeline(rows: run.timeline.past, run: run, isPast: true)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                    // Only now is it known how far a step has moved the current entry down.
                                    withAnimation(pastHeight == nil ? nil : .planEdit) {
                                        reader.scrollTo(ID.current, anchor: .top)
                                    }
                                    pastHeight = height
                                }
                            VStack(alignment: .leading, spacing: 0) {
                                RunCard(runs: runs, run: run)
                                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                                upcoming
                            }
                            // The rows keep their own height, free space stays below them.
                            .fixedSize(horizontal: false, vertical: true)
                            // So that the current entry can always sit at the top.
                            .frame(minHeight: area.size.height, alignment: .top)
                            .id(ID.current)
                        }
                        .padding(.horizontal, padding)
                    }
                    .scrollIndicators(.hidden)
                    // Whoever scrolls decides where the page stays.
                    .onScrollPhaseChange { _, phase in
                        if phase == .tracking || phase == .interacting { settling?.cancel() }
                    }
                    .onScrollGeometryChange(for: Bool.self) { [wasAway = isAway, top = pastHeight ?? 0, height = cardHeight] page in
                        EntryPosition(top: top, height: height).isAway(in: page, wasAway: wasAway)
                    } action: { _, isAway in self.isAway = isAway }
                }
            }
            .onAppear { reader.scrollTo(ID.current, anchor: .top) }
            // Only a step or another day moves the page, never the passing of time.
            .onChange(of: run.phase) {
                withAnimation(.planEdit) { reader.scrollTo(ID.current, anchor: .top) }
                settle(reader)
            }
            .onChange(of: runs.showRequests) {
                withAnimation(.planEdit) { reader.scrollTo(ID.current, anchor: .top) }
            }
            .onChange(of: run.day) { reader.scrollTo(ID.current, anchor: .top) }
        }
    }

    private enum ID { case current }

    /// The rows above are still growing while the page moves, so on a busy phone it can end up a row
    /// short. Once everything stands still, this makes up for it. Usually there is nothing left to do.
    private func settle(_ reader: ScrollViewProxy) {
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            withAnimation(.planEdit) { reader.scrollTo(ID.current, anchor: .top) }
        }
    }

    // MARK: Header

    private func header(onReturn: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(.largeTitle.bold())
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("run-title")
                Spacer(minLength: 0)
                RunCorner(todos: todos, desk: desk, isWaiting: runs.unclearPlan != nil, onSettings: onSettings)
                    .layoutPriority(1)
            }
            .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(run.day.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if isAway {
                    Button(returnTitle, action: onReturn)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                        .tint(.indigo)
                        .transition(.takingTurns)
                        .accessibilityIdentifier("run-return")
                } else {
                    Text(position)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .id(position)
                        .transition(.takingTurns)
                        .accessibilityIdentifier("run-position")
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            // Both have to fit beside each other.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .animation(.pageChange, value: isAway)
            // Room to touch, without moving the lines apart.
            .padding(.vertical, -12)
            if run.isExample { ExampleMenu(runs: runs) }
            if runs.canMoveToToday, run.nextStep != nil {
                MoveToTodayButton(runs: runs)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .tint(.indigo)
            }
            if runs.isUnsaved { UnsavedLabel() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, padding)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var title: String {
        if run.day == runs.today { return "Heute" }
        return run.day == runs.today.adding(days: -1) ? "Gestern" : run.day.weekday
    }

    private var position: String {
        let count = run.blocks.count
        if let position = run.position { return "Block \(position) von \(count)" }
        return "\(run.completions.count) von \(count) beendet"
    }

    private var returnTitle: String {
        switch run.phase {
        case .ready, .active: "Zum Block"
        case .pause: "Zur Pause"
        case .finished: "Zum Tagesende"
        }
    }

    // MARK: Below the card

    @ViewBuilder
    private var upcoming: some View {
        let rows = run.timeline.upcoming
        if !rows.isEmpty {
            Text("Danach")
                .font(.headline)
                .padding(.top, 28)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            RunTimeline(rows: rows, run: run, isPast: false)
                .padding(.bottom, 32)
        }
    }
}

/// Where the current entry lies on the page.
struct EntryPosition {
    let top: CGFloat
    let height: CGFloat

    func isAway(in page: ScrollGeometry, wasAway: Bool) -> Bool {
        isAway(offset: page.contentOffset.y, viewport: page.bounds.height, content: page.contentSize.height, insets: page.contentInsets, wasAway: wasAway)
    }

    /// The way back is only needed once most of the entry is out of sight. Pulling the page beyond
    /// its ends doesn't count, it springs back by itself.
    func isAway(offset: CGFloat, viewport: CGFloat, content: CGFloat, insets: EdgeInsets = EdgeInsets(), wasAway: Bool) -> Bool {
        let first = -insets.top
        let last = max(first, content + insets.bottom - viewport)
        let start = min(max(offset, first), last) + insets.top
        let end = start + viewport - insets.top - insets.bottom
        let whole = min(height, end - start)
        guard whole > 0 else { return false }
        let visible = min(top + height, end) - max(top, start)
        // Two limits, so that small movements at one of them don't switch back and forth.
        return visible < whole * (wasAway ? 0.75 : 0.5)
    }
}

// MARK: - Card

/// The block or the pause it is about now.
private struct RunCard: View {
    let runs: RunStore
    let run: DayRun

    @Environment(LibraryStore.self) private var library
    @Environment(PCStore.self) private var pcs: PCStore?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let hint { hint }
            RunTimeView(runs: runs, run: run) { reading in
                VStack(alignment: .leading, spacing: 18) {
                    heading(reading)
                    if let workspace { PCWorkspacePill(workspace: workspace) }
                    if showsTime { time(reading).transition(.afterTheButton) }
                }
            }
            VStack(spacing: 4) {
                RunActionButton(runs: runs, run: run)
                if isStopped { RunResumeButton(runs: runs) }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.blockBackground)
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(LinearGradient(colors: [run.tint.opacity(0.16), run.tint.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("run-card")
    }

    private var isStopped: Bool { run.isActive && !run.isMeasuring }
    private var showsTime: Bool { run.isActive || run.isMeasuring }

    private var hint: AnyView? {
        switch run.phase {
        case .ready:
            if let anchor = run.anchorBeforeBlock {
                AnyView(hintLabel(anchor.name, symbol: anchor.symbol, tint: PaletteTool.anchor.tint))
            } else {
                AnyView(hintLabel("Als Nächstes", symbol: "list.bullet", tint: .secondary))
            }
        case .pause:
            run.blockBeforePause.map { AnyView(hintLabel("Nach \(library.title(of: $0))", symbol: "checkmark", tint: .secondary)) }
        case .active, .finished: nil
        }
    }

    private func hintLabel(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
    }

    private func heading(_ reading: RunReading) -> some View {
        HStack(spacing: 14) {
            RunSymbol(symbol: run.symbol, tint: run.tint, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(library.title(of: run))
                    .font(.title2.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("run-name")
                if let detail = detail(reading) {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("run-detail")
                }
            }
            if let end = reading.endText {
                Spacer(minLength: 8)
                Text(end.prefix(1).uppercased() + end.dropFirst())
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .accessibilityIdentifier("run-end")
            }
        }
    }

    private func detail(_ reading: RunReading) -> String? {
        switch run.phase {
        case .ready:
            return run.currentBlock?.durationMinutes.map { "\($0) min" } ?? "Stoppuhr"
        // The pill below names the workspace.
        case .active: return nil
        case .pause: return run.blockAfterPause.map { "Danach \(library.title(of: $0))" }
        // The header counts the blocks.
        case .finished: return nil
        }
    }

    private var workspace: Workspace? {
        run.workspaceOnPC { pcs?.isActive($0) == true }.map { library.current($0) }
    }

    private func time(_ reading: RunReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Side by side where it fits, below each other with large text.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { timeTexts(reading) }
                VStack(alignment: .leading, spacing: 0) { timeTexts(reading) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading.spoken)
            .accessibilityValue(reading.value)
            .accessibilityIdentifier("run-time")
            if let progress = reading.progress {
                RunProgress(value: progress, tint: run.tint)
            }
        }
    }

    @ViewBuilder
    private func timeTexts(_ reading: RunReading) -> some View {
        Text(reading.unit.map { "\(reading.value) \($0)" } ?? reading.value)
            .font(.system(.largeTitle, design: .default, weight: .semibold))
            .monospacedDigit()
        Text(reading.caption)
            .font(.subheadline)
            .foregroundStyle(isStopped ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .id(run.captionID)
            .transition(.takingTurns)
    }
}

// MARK: - Timeline

private struct RunSymbol: View {
    let symbol: String
    let tint: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: .circle)
            .accessibilityHidden(true)
    }
}

/// Blocks, pauses and anchors as one continuous list.
private struct RunTimeline: View {
    let rows: [TimelineRow]
    let run: DayRun
    let isPast: Bool

    @Environment(LibraryStore.self) private var library

    private let symbolSize: CGFloat = 34

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                switch row {
                case .block(let block): self.block(block)
                case .pause(_, let minutes): pause(minutes)
                case .anchor(let anchor, _, _): self.anchor(anchor)
                case .slot: EmptyView()
                }
            }
        }
        .padding(.bottom, isPast && !rows.isEmpty ? 16 : 0)
    }

    private func block(_ block: ActivityBlock) -> some View {
        HStack(spacing: 14) {
            RunSymbol(symbol: isPast ? "checkmark" : block.kind.symbol, tint: isPast ? .secondary : block.kind.tint, size: symbolSize)
            Text(library.title(of: block))
                .font(.body.weight(.medium))
                .foregroundStyle(isPast ? .secondary : .primary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(value(of: block))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(isPast ? "past-block" : "next-block")
    }

    private func value(of block: ActivityBlock) -> String {
        guard isPast else { return block.durationMinutes.map { "\($0) min" } ?? "Stoppuhr" }
        guard block.kind == .sport, let seconds = run.seconds(of: block.id) else { return "Beendet" }
        return RunReading.stopwatch(seconds)
    }

    private func pause(_ minutes: Int) -> some View {
        Text("\(minutes) min Pause")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.leading, symbolSize + 14)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            // Behind the row, so that the line follows its height instead of stretching it.
            .background(alignment: .leading) { ThreadLine().frame(width: symbolSize) }
            .geometryGroup()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("next-pause")
    }

    private func anchor(_ anchor: Anchor) -> some View {
        HStack(spacing: 14) {
            Image(systemName: anchor.symbol)
                .font(.callout.weight(.medium))
                .foregroundStyle(PaletteTool.anchor.tint)
                .frame(width: symbolSize)
            Text(anchor.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .layoutPriority(1)
            Rectangle()
                .fill(.quaternary)
                .frame(minWidth: 12)
                .frame(height: 1)
        }
        .opacity(isPast ? 0.6 : 1)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("run-anchor")
    }
}

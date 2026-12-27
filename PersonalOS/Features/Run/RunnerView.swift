import SwiftUI

/// On its side: the same run as a calm full screen. The time in the middle, everything else at the edges.
struct RunnerView: View {
    let runs: RunStore
    let run: DayRun

    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsWorkspace = false

    var body: some View {
        GeometryReader { area in
            VStack(spacing: 0) {
                top
                Spacer(minLength: 0)
                RunTimeView(runs: runs, run: run) { reading in
                    time(reading, height: area.size.height)
                }
                Spacer(minLength: 0)
                bottom(width: area.size.width)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 16)
        .background { background }
        // Larger sizes would push the controls off the screen. The time is large already.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .persistentSystemOverlays(.hidden)
        .modifier(KeepsScreenOn(isOn: run.isMeasuring && scenePhase == .active))
        .onChange(of: run.phase) { showsWorkspace = false }
    }

    private var background: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            RadialGradient(colors: [run.tint.opacity(0.14), .clear], center: .bottom, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }

    // MARK: Top

    private var top: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: run.symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(run.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(library.title(of: run))
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("run-name")
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 12)
            if runs.isUnsaved { UnsavedLabel() }
            if let workspace { workspaceButton(workspace) }
        }
        .frame(minHeight: 48)
    }

    private var note: String? {
        if run.isExample { return "Beispieltag" }
        return run.day == runs.today ? nil : run.day.title
    }

    private var workspace: Workspace? {
        run.currentBlock?.workspace.map { library.current($0) }
    }

    private func workspaceButton(_ workspace: Workspace) -> some View {
        Button { showsWorkspace = true } label: {
            Label(workspace.name, systemImage: "desktopcomputer")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .frame(minHeight: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("run-workspace")
        .popover(isPresented: $showsWorkspace) {
            WorkspacePreview(workspace: workspace, setup: library.library.workspaces.first { $0.id == workspace.id }?.setup)
                .environment(\.computerStatus, .unknown)
                .presentationCompactAdaptation(.popover)
        }
    }

    // MARK: Middle

    private func time(_ reading: RunReading, height: CGFloat) -> some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(reading.value)
                    .font(.system(size: height * (run.phase == .finished ? 0.26 : 0.4), weight: .regular))
                    .monospacedDigit()
                if let unit = reading.unit {
                    Text(unit)
                        .font(.system(size: height * 0.12))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            Text(detail(reading))
                .font(.title3)
                .foregroundStyle(run.isActive && !run.isMeasuring ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .id(run.captionID)
                .transition(.takingTurns)
        }
        .frame(maxWidth: .infinity)
        .id(run.placeID)
        .transition(.takingTurns)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.spoken), \(detail(reading))")
        .accessibilityValue(reading.value)
        .accessibilityIdentifier("run-time")
    }

    private func detail(_ reading: RunReading) -> String {
        if case .pause = run.phase, let next = run.blockAfterPause {
            return "\(reading.isOver ? "\(reading.caption) · danach" : "Danach") \(library.title(of: next))"
        }
        return [reading.caption, reading.endText].compactMap(\.self).joined(separator: " · ")
    }

    // MARK: Bottom

    private func bottom(width: CGFloat) -> some View {
        HStack(spacing: 28) {
            ZStack(alignment: .leading) {
                Color.clear
                if run.isActive, !run.isMeasuring {
                    RunResumeButton(runs: runs)
                } else {
                    RunTimeView(runs: runs, run: run) { reading in
                        if let progress = reading.progress {
                            RunProgress(value: progress, tint: run.tint)
                        }
                    }
                }
            }
            RunActionButton(runs: runs, run: run)
                .frame(width: min(260, width * 0.4))
        }
        .frame(height: 52)
    }
}

/// What the workspace looks like on the PC. Only a picture: nothing is started.
private struct WorkspacePreview: View {
    let workspace: Workspace
    let setup: WorkspaceSetup?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Text(workspace.name).font(.headline)
                Spacer(minLength: 16)
                if let setup { ComputerStatusLabel(name: setup.computer) }
            }
            if let setup {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(setup.monitors) { MonitorView(monitor: $0) }
                }
                .frame(maxWidth: setup.monitors.count == 1 ? 190 : .infinity)
                .frame(maxWidth: .infinity)
            }
            Text("Nur eine Vorschau. Auf dem PC wird nichts gestartet.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 380)
    }
}

/// Keeps the screen on while time is measured in front, and puts back whatever was set before.
private struct KeepsScreenOn: ViewModifier {
    let isOn: Bool

    @State private var previous: Bool?

    func body(content: Content) -> some View {
        content
            .onChange(of: isOn, initial: true) { _, isOn in set(isOn) }
            .onDisappear { set(false) }
    }

    private func set(_ isOn: Bool) {
        let app = UIApplication.shared
        if isOn, previous == nil {
            previous = app.isIdleTimerDisabled
            app.isIdleTimerDisabled = true
        } else if !isOn, let previous {
            app.isIdleTimerDisabled = previous
            self.previous = nil
        }
    }
}

#Preview("Bereit", traits: .landscapeLeft) {
    let runs = RunStore { _ in DayEntry(status: .planned, plan: .sample()) }
    RunView(runs: runs, library: LibraryStore())
}

import SwiftUI

extension EnvironmentValues {
    /// Opens the PC card, with the workspace of a block if there is one.
    @Entry var openPCCard: (@MainActor @Sendable (_ linked: String?) -> Void)?
}

/// How far the card has come in from the right edge. The finger moves it, or a spring does.
@MainActor
@Observable
final class PCCardState {
    private(set) var isShown = false
    /// 0 outside, 1 in its place.
    private(set) var progress: CGFloat = 0
    private(set) var linked: String?
    /// Another number is another opening, which begins with a new selection.
    private(set) var openings = 0

    static let spring = Animation.spring(duration: 0.34, bounce: 0.12)

    func open(linked: String? = nil) {
        begin(linked: linked)
        withAnimation(Self.spring) { progress = 1 }
    }

    func close() {
        guard isShown else { return }
        let opening = openings
        withAnimation(Self.spring) { progress = 0 } completion: {
            // Meanwhile it may have been opened again.
            if self.openings == opening, self.progress == 0 { self.isShown = false }
        }
    }

    // The finger

    func pull(_ fraction: CGFloat) {
        if !isShown { begin(linked: nil) }
        progress = min(1, max(0, fraction))
    }

    /// - Parameter speed: in card widths per second, positive towards open.
    func release(speed: CGFloat) {
        guard isShown else { return }
        if abs(speed) > 0.9 ? speed > 0 : progress > 0.45 { withAnimation(Self.spring) { progress = 1 } } else { close() }
    }

    private func begin(linked: String?) {
        if !isShown { progress = 0 }
        self.linked = linked
        isShown = true
        openings += 1
    }
}

/// Lets a workspace be pulled in from the right edge of the iPhone, wherever the page is.
struct PCCardHost: ViewModifier {
    let card: PCCardState
    let library: LibraryStore
    var isCovered = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        GeometryReader { area in
            let isWide = area.size.width > area.size.height
            let width = min(isWide ? 620 : 390, area.size.width - 28)
            content
                .frame(width: area.size.width, height: area.size.height)
                .environment(\.openPCCard, { linked in card.open(linked: linked) })
                .accessibilityHidden(card.isShown)
                // The arrangement beneath stays recognisable, only calm.
                .blur(radius: 7 * card.progress)
                .overlay {
                    if card.isShown {
                        Color.black.opacity(0.42 * card.progress)
                            .contentShape(.rect)
                            .onTapGesture { card.close() }
                            // Last, so that the strip beside the camera also closes the card in landscape.
                            .ignoresSafeArea()
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .trailing) {
                    if card.isShown {
                        PCCard(library: library, linked: card.linked, isWide: isWide) { card.close() }
                            .id(card.openings)
                            .frame(width: width)
                            .padding(.trailing, 14)
                            .frame(maxHeight: .infinity)
                            // A little further, so that no shadow peeks in.
                            .offset(x: reduceMotion ? 0 : (1 - card.progress) * (width + 60))
                            .opacity(reduceMotion ? card.progress : 1)
                            .gesture(back(width))
                            .accessibilityAction(.escape) { card.close() }
                    }
                }
                .background {
                    EdgePull(isEnabled: !card.isShown && !isCovered) { distance in
                        card.pull(distance / width)
                    } onEnd: { speed in
                        card.release(speed: speed / width)
                    }
                }
        }
    }

    private func back(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { drag in
                let way = drag.translation.width
                guard way > 0, way > abs(drag.translation.height) || card.progress < 1 else { return }
                card.pull(1 - way / width)
            }
            .onEnded { drag in
                guard card.progress < 1 else { return }
                card.release(speed: -drag.velocity.width / width)
            }
    }
}

/// A pull that begins at the right edge and goes to the left. Everything else is left to the page.
/// It sits on the window: in landscape the edge lies outside the page, and empty places take no touches.
private struct EdgePull: UIViewRepresentable {
    let isEnabled: Bool
    let onPull: (CGFloat) -> Void
    let onEnd: (CGFloat) -> Void

    func makeUIView(context: Context) -> Host { Host() }

    func updateUIView(_ host: Host, context: Context) {
        (host.onPull, host.onEnd) = (onPull, onEnd)
        host.isWanted = isEnabled
    }

    static func dismantleUIView(_ host: Host, coordinator: Void) { host.detach() }

    final class Host: UIView, UIGestureRecognizerDelegate {
        var onPull: (CGFloat) -> Void = { _ in }
        var onEnd: (CGFloat) -> Void = { _ in }
        /// Only decides whether a new pull may begin. The running one goes on.
        var isWanted = false
        private var recognizer: UIPanGestureRecognizer?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Only made in code") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard let window else { return }
            let new = UIPanGestureRecognizer(target: self, action: #selector(pulled))
            new.maximumNumberOfTouches = 1
            new.delegate = self
            window.addGestureRecognizer(new)
            recognizer = new
        }

        func detach() {
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
        }

        @objc private func pulled(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed: onPull(-recognizer.translation(in: recognizer.view).x)
            case .ended: onEnd(-recognizer.velocity(in: recognizer.view).x)
            case .cancelled, .failed: onEnd(-1000)
            default: break
            }
        }

        /// The edge itself, and in landscape the empty strip beside the page.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isWanted, let window else { return false }
            return touch.location(in: window).x > window.bounds.width - max(24, window.safeAreaInsets.right)
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isWanted, let way = (gestureRecognizer as? UIPanGestureRecognizer)?.translation(in: window) else { return false }
            return way.x < 0 && abs(way.x) > abs(way.y)
        }

        /// From the edge, everything else waits for it.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }
}

// MARK: - Card

/// One workspace on the PC: what it looks like, whether it is running, and the one thing to do with it.
struct PCCard: View {
    let library: LibraryStore
    let linked: String?
    let isWide: Bool
    let onClose: () -> Void

    @Environment(PCStore.self) private var pcs: PCStore?
    @State private var place: PCStore.Place?
    @State private var isEnding = false
    /// The user has chosen, so nothing that arrives later changes the selection.
    @State private var hasChosen = false

    private let shape = RoundedRectangle(cornerRadius: 29, style: .continuous)

    var body: some View {
        Group {
            if let pcs {
                ViewThatFits(in: .vertical) {
                    content(pcs)
                    ScrollView { content(pcs) }.scrollIndicators(.hidden)
                }
                .task { await pcs.look() }
                .onAppear {
                    pcs.clearMessage()
                    select(pcs)
                }
                .onChange(of: pcs.overview) { if !hasChosen { select(pcs) } }
                // The result belongs to what was started, not to what is looked at next.
                .onChange(of: place) { withAnimation(.pageChange) { isEnding = false } }
                .sensoryFeedback(trigger: pcs.pending) { old, new in
                    guard old != nil, new == nil else { return nil }
                    return pcs.message?.isProblem == true ? .warning : .success
                }
            }
        }
        .background {
            shape.fill(Color.blockBackground)
                .overlay { shape.fill(LinearGradient(colors: [.indigo.opacity(0.16), .indigo.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
                .overlay { shape.strokeBorder(.primary.opacity(0.1), lineWidth: 1) }
                .shadow(color: .black.opacity(0.3), radius: 28, y: 12)
        }
        .clipShape(shape)
        // Larger sizes would leave no room for the arrangement.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("pc-card")
    }

    private func select(_ pcs: PCStore) { place = pcs.start(linked: linked, in: library) }

    @ViewBuilder
    private func content(_ pcs: PCStore) -> some View {
        let entries = pcs.entries(in: library)
        let entry = entries.first { $0.id == place }
        VStack(alignment: .leading, spacing: 16) {
            header(pcs, entry)
            if let entry {
                if isWide, !isEnding {
                    HStack(alignment: .center, spacing: 24) {
                        PCLayoutView(layout: entry.preview.layout, spacing: 10, isLit: isActive(entry, pcs))
                            .frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 16) {
                            heading(pcs, entry, entries)
                            action(pcs, entry)
                        }
                        .frame(width: 240)
                    }
                } else if isEnding {
                    ending(pcs, entry)
                } else {
                    heading(pcs, entry, entries)
                    PCLayoutView(layout: entry.preview.layout, spacing: 10, isLit: isActive(entry, pcs))
                        .padding(.vertical, 6)
                    action(pcs, entry)
                }
            } else {
                missing(pcs, entries)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Header

    private func header(_ pcs: PCStore, _ entry: PCStore.Entry?) -> some View {
        HStack(spacing: 8) {
            if let pc = entry?.pc ?? pcs.pcs.first {
                let status = pcs.status(of: pc)
                Circle().fill(status.tint).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(Self.title(of: status, name: pcs.pcs.count > 1 ? pc.name : "PC"))
                    .contentTransition(.opacity)
                    .accessibilityIdentifier("pc-status")
            } else {
                Text("PC")
            }
            Spacer(minLength: 8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(Color(uiColor: .tertiarySystemFill), in: .circle)
                    .padding(6)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .padding(-6)
            .accessibilityLabel("Schließen")
            .accessibilityIdentifier("pc-close")
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    static func title(of status: PCStore.Status, name: String) -> String {
        switch status {
        case .ready: "\(name) bereit"
        case .locked: "\(name) gesperrt"
        case .offline: "\(name) offline"
        case .unknown: "Status unbekannt"
        }
    }

    // MARK: Name

    private func heading(_ pcs: PCStore, _ entry: PCStore.Entry, _ entries: [PCStore.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            chooser(pcs, entry.name, entries)
            let note = note(pcs, entry)
            Text(note.text)
                .font(.subheadline)
                .foregroundStyle(note.isProblem ? AnyShapeStyle(.orange) : note.isActive ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
                .id(note.text)
                .transition(.takingTurns)
                .accessibilityIdentifier("pc-note")
        }
    }

    /// Only another picture. Nothing is sent.
    private func chooser(_ pcs: PCStore, _ name: String, _ entries: [PCStore.Entry]) -> some View {
        Menu {
            Picker("Workspace", selection: Binding(get: { place }, set: { new in
                guard let new else { return }
                hasChosen = true
                pcs.clearMessage()
                pcs.choose(new)
                withAnimation(.pageChange) { place = new }
            })) {
                ForEach(entries) { entry in
                    Text(label(of: entry, pcs)).tag(PCStore.Place?.some(entry.id))
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(name)
                    .font(.title2.bold())
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .disabled(entries.isEmpty || pcs.pending != nil)
        .accessibilityLabel("Workspace")
        .accessibilityValue(name)
        .accessibilityIdentifier("pc-workspace")
    }

    private func label(of entry: PCStore.Entry, _ pcs: PCStore) -> String {
        let name = pcs.pcs.count > 1 ? "\(entry.name) · \(entry.pc.name)" : entry.name
        return isActive(entry, pcs) ? "\(name) · Aktiv" : name
    }

    private func isActive(_ entry: PCStore.Entry, _ pcs: PCStore) -> Bool { pcs.active(on: entry.pc) == entry.preview.workspace }

    private func note(_ pcs: PCStore, _ entry: PCStore.Entry) -> (text: String, isProblem: Bool, isActive: Bool) {
        if pcs.pending != nil { return ("Warte auf Bestätigung vom PC …", false, false) }
        if let message = pcs.message, message.pc == entry.pc.id { return (message.text, message.isProblem, !message.isProblem) }
        switch pcs.status(of: entry.pc) {
        case .unknown: return (pcs.hasRead ? "Keine aktuelle Rückmeldung vom PC." : "Zuletzt gespeicherte Anordnung", false, false)
        case .offline: return ("Zuletzt gespeicherte Anordnung", false, false)
        case .locked: return ("Am PC entsperren, um ihn zu steuern.", false, false)
        case .ready: break
        }
        if isActive(entry, pcs) { return entry.pc.isChanged ? ("Aktiv · Anordnung am PC geändert", false, true) : ("Auf dem PC aktiv", false, true) }
        if let active = pcs.active(on: entry.pc) {
            return ("Aktiv am PC · \(library.library.workspaces.first { $0.id == active }?.workspace.name ?? "ein anderer Workspace")", false, false)
        }
        return (entry.pc.session == nil ? entry.preview.layout.summary : "Aktiv am PC · ein anderer Workspace", false, false)
    }

    // MARK: Action

    @ViewBuilder
    private func action(_ pcs: PCStore, _ entry: PCStore.Entry) -> some View {
        let isWaiting = pcs.pending != nil, isReady = pcs.status(of: entry.pc) == .ready, isActive = isActive(entry, pcs)
        let title = isWaiting ? "Bitte warten …" : !isReady ? "Steuerung nicht verfügbar"
            : isActive ? "Workspace beenden" : entry.pc.session == nil ? "Workspace starten" : "Workspace wechseln"
        Button {
            if isActive {
                pcs.clearMessage()
                withAnimation(.pageChange) { isEnding = true }
            } else {
                hasChosen = true
                withAnimation(.pageChange) {
                    _ = pcs.perform(entry.pc.session == nil ? .start : .change, on: entry.pc.id, workspace: entry.preview.workspace)
                }
            }
        } label: {
            HStack(spacing: 10) {
                if isWaiting { ProgressView().controlSize(.small) }
                Text(title).id(title).transition(.takingTurns)
            }
            .geometryGroup()
        }
        .buttonStyle(RunButtonStyle(tint: isReady && !isActive && !isWaiting ? .indigo : nil))
        .disabled(!isReady || isWaiting)
        .opacity(isReady || isWaiting ? 1 : 0.55)
        .accessibilityIdentifier("pc-action")
    }

    // MARK: Ending

    private func ending(_ pcs: PCStore, _ entry: PCStore.Entry) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Workspace beenden")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(entry.pc.canRestore
                    ? "Möchtest du zum Desktop vor dem ersten Start zurück? Kein Fenster wird geschlossen."
                    : "Alle Fenster bleiben, wo sie sind. Die Anordnung von vorher gibt es nicht mehr.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                if entry.pc.canRestore {
                    Button("Desktop wiederherstellen") { end(.restore, pcs, entry) }
                        .buttonStyle(RunButtonStyle(tint: .indigo))
                        .accessibilityIdentifier("pc-restore")
                }
                Button("Anordnung beibehalten") { end(.keep, pcs, entry) }
                    .buttonStyle(RunButtonStyle(tint: entry.pc.canRestore ? nil : .indigo))
                    .accessibilityIdentifier("pc-keep")
                Button("Zurück") { withAnimation(.pageChange) { isEnding = false } }
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pc-back")
            }
            .disabled(pcs.status(of: entry.pc) != .ready)
        }
        .transition(.takingTurns)
    }

    private func end(_ action: PCAction, _ pcs: PCStore, _ entry: PCStore.Entry) {
        hasChosen = true
        withAnimation(.pageChange) {
            isEnding = false
            _ = pcs.perform(action, on: entry.pc.id)
        }
    }

    // MARK: Nothing to show

    @ViewBuilder
    private func missing(_ pcs: PCStore, _ entries: [PCStore.Entry]) -> some View {
        let name = linked.flatMap { id in library.library.workspaces.first { $0.id == id }?.workspace.name }
        VStack(alignment: .leading, spacing: 6) {
            if let name, !entries.isEmpty {
                chooser(pcs, name, entries)
            } else {
                Text(name ?? "Dein PC").font(.title2.bold())
            }
            Text(reason(pcs, name))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pc-note")
        }
        .padding(.bottom, 4)
    }

    private func reason(_ pcs: PCStore, _ name: String?) -> String {
        if !pcs.isSignedIn { return "Melde dich in den Einstellungen an, um deinen PC zu sehen." }
        if pcs.isMissing { return "In deiner Datenbank fehlt noch die Erweiterung für PCs." }
        if !pcs.hasRead, pcs.pcs.isEmpty { return "Gerade keine Verbindung. Sobald sie da ist, erscheint dein PC hier." }
        if pcs.pcs.isEmpty { return "Noch kein PC verbunden. Öffne Personal OS auf deinem PC und wähle „PC verbinden“." }
        return name == nil ? "Speichere am PC eine Anordnung. Sie erscheint dann hier." : "Für diesen Workspace ist am PC noch keine Anordnung gespeichert."
    }
}

/// The workspace of a block. Says whether it is running and leads to the card.
struct PCWorkspacePill: View {
    let workspace: Workspace

    @Environment(PCStore.self) private var pcs: PCStore?
    @Environment(\.openPCCard) private var open

    var body: some View {
        let isActive = pcs?.isActive(workspace.id) == true
        Button { open?(workspace.id) } label: {
            HStack(spacing: 6) {
                Image(systemName: "display").imageScale(.small).foregroundStyle(isActive ? .green : .secondary)
                Text(isActive ? "\(workspace.name) · Aktiv" : workspace.name)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color(uiColor: .tertiarySystemFill), in: .capsule)
            // At least 44 points to touch.
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .accessibilityLabel("Workspace \(workspace.name)")
        .accessibilityValue(isActive ? "Aktiv auf dem PC" : "")
        .accessibilityHint("Zeigt den Workspace auf dem PC")
        .accessibilityIdentifier("run-workspace")
    }
}

extension DayRun {
    /// The workspace it is about now. During a pause the one of the last block, as long as it is still running:
    /// a block and its workspace end independently.
    func workspaceOnPC(isActive: (String) -> Bool) -> Workspace? {
        if let workspace = currentBlock?.workspace { return workspace }
        guard case .pause = phase, let workspace = blockBeforePause?.workspace, isActive(workspace.id) else { return nil }
        return workspace
    }
}

import SwiftUI

/// The first start, as one continuous scene. The texts and the form are ordinary system components on top of it.
struct OnboardingView: View {
    @State private var flow: Onboarding
    @State private var director = SceneDirector()
    @State private var isLeaving = false
    @State private var textHeight: CGFloat = 0
    @State private var hasAppeared = false
    /// The whole window, also under the keyboard.
    @State private var window = CGSize.zero
    @State private var stageFrame = CGRect.zero
    @FocusState private var focus: Field?

    /// The app takes over.
    let onFinish: () -> Void
    /// Only in the preview: from the beginning.
    var onReplay: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private enum Field { case email, password }

    private var isWide: Bool { window.width > window.height && window.width >= 640 }
    private var margin: CGFloat { isWide && window.height >= 600 ? 56 : 24 }
    /// A phone on its side, or very large type: the form comes before everything else.
    private var isTight: Bool { verticalSizeClass == .compact || typeSize.isAccessibilitySize }

    init(account: any OnboardingAccount, isPreview: Bool = false, onReplay: @escaping () -> Void = {}, onFinish: @escaping () -> Void) {
        _flow = State(initialValue: Onboarding(account: account, isPreview: isPreview))
        self.onReplay = onReplay
        self.onFinish = onFinish
    }

    var body: some View {
        // The header above and not over the page, so that nothing scrolls behind it.
        VStack(spacing: 0) {
            header
            PageLayout(isWide: isWide, margin: margin) {
                stage
                column
            }
            .animation(.smooth(duration: 0.45), value: flow.step)
            .animation(.smooth(duration: 0.3), value: flow.problem)
            .animation(.smooth(duration: 0.3), value: flow.needsSignIn)
            .animation(.smooth(duration: 0.3), value: focus == nil)
            .opacity(isLeaving ? 0 : 1)
        }
        .background {
            SceneView(director: director)
                .onGeometryChange(for: CGSize.self, of: \.size) { window = $0 }
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .onChange(of: stageFrame) { place() }
        .onChange(of: window) { place() }
        .foregroundStyle(.white)
        .environment(\.locale, Locale(identifier: "de_DE"))
        .onAppear(perform: begin)
        .onChange(of: flow.step) { _, step in show(step) }
        .onChange(of: flow.progress) { _, progress in director.fill(progress) }
        .onChange(of: flow.isBusy) { _, isBusy in director.setBusy(isBusy) }
        .onChange(of: flow.account.isConfirmed) { flow.confirm() }
        .onChange(of: reducesMotion) { _, isReduced in director.isStill = isReduced }
        .task(id: flow.step) { await typeExample() }
    }

    // MARK: Layout

    /// As high as its content, and scrolling only where that doesn't fit.
    private var column: some View {
        VStack(spacing: 0) {
            ScrollView {
                texts
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, isTight ? 14 : 24)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { textHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .frame(maxHeight: textHeight)
            action
        }
        .padding(.bottom, 12)
    }

    /// The room for the scene. It draws across the whole window; this only says where its middle is.
    private var stage: some View {
        GeometryReader { room in
            Color.clear
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { director.tilt($0.translation) }
                        .onEnded { _ in director.tilt(nil) }
                )
                .onChange(of: room.frame(in: .global), initial: true) { _, frame in stageFrame = frame }
        }
        .accessibilityHidden(true)
    }

    private func place() {
        guard window != .zero, stageFrame != .zero else { return }
        director.place(stage: stageFrame.insetBy(dx: 8, dy: 0), in: window)
    }

    // MARK: Around the steps

    private var header: some View {
        HStack(spacing: 10) {
            Image(.appMark)
                .resizable()
                .frame(width: 26, height: 26)
                .clipShape(.rect(cornerRadius: 7, style: .continuous))
            Text("Personal OS").font(.headline)
            Spacer()
            if flow.isPreview {
                Text("Vorschau")
                    .font(.subheadline)
                    .foregroundStyle(Palette.quiet)
                Button("Von vorn", systemImage: "arrow.counterclockwise", action: onReplay)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityIdentifier("onboarding-replay")
                Button("Schließen", systemImage: "xmark", action: onFinish)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityIdentifier("onboarding-close")
            } else if flow.step == .signIn {
                // The app also works without an account, as before.
                Button("Später", action: onFinish)
                    .foregroundStyle(Palette.quiet)
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityHint("Du kannst dich jederzeit in den Einstellungen anmelden.")
                    .accessibilityIdentifier("onboarding-later")
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 44)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, margin)
        .padding(.top, 8)
        .opacity(isLeaving ? 0 : 1)
        .animation(.smooth(duration: 0.3), value: flow.step)
    }

    // MARK: Steps

    private var texts: some View {
        ZStack(alignment: .bottomLeading) {
            switch flow.step {
            case .welcome where !hasAppeared: Color.clear.frame(height: 1)
            case .welcome:
                StepText(title: "Willkommen.", text: "Auf dem iPad planst du deinen Tag. Dein iPhone begleitet dich durch ihn.")
                    .transition(.step(delay: 0.35))
            case .signIn:
                VStack(alignment: .leading, spacing: isTight ? 12 : 20) {
                    if !flow.needsSignIn {
                        StepText(title: "Anmelden", text: "Dein Konto ist verbunden. Es fehlt nur noch der erste Abgleich.")
                    } else if !isTight || focus == nil {
                        StepText(title: "Anmelden", text: isTight ? nil : "Mit deinem persönlichen Konto, damit iPad und iPhone denselben Tag zeigen.")
                    }
                    if flow.needsSignIn { form }
                    if let problem = flow.problem {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                            .accessibilityIdentifier("onboarding-problem")
                    }
                }
                .transition(.step(delay: 0.2))
            case .connected:
                StepText(title: "Verbunden.", text: flow.summary)
                    .transition(.step(delay: 0.75))
            }
        }
    }

    private var form: some View {
        VStack(spacing: 0) {
            row("envelope") {
                TextField("E-Mail", text: $flow.email, prompt: Text("E-Mail").foregroundStyle(Palette.quiet))
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .email)
                    .onSubmit { focus = .password }
                    .accessibilityIdentifier("onboarding-email")
            }
            Divider().overlay(.white.opacity(0.12)).padding(.leading, typeSize.isAccessibilitySize ? 16 : 52)
            row("lock") {
                SecureField("Passwort", text: $flow.password, prompt: Text("Passwort").foregroundStyle(Palette.quiet))
                    .textContentType(.password)
                    .submitLabel(.go)
                    .focused($focus, equals: .password)
                    .onSubmit(connect)
                    .accessibilityIdentifier("onboarding-password")
            }
        }
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08)) }
        // In the preview nothing can be typed, so that no real password ends up here.
        .disabled(flow.isBusy || flow.isPreview)
        .tint(Palette.lavender)
    }

    private func row(_ symbol: String, @ViewBuilder field: () -> some View) -> some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .foregroundStyle(Palette.lavender)
                    .frame(width: 22)
                    .accessibilityHidden(true)
            }
            field()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: isTight ? 46 : 54)
    }

    private var action: some View {
        Button(action: act) {
            Text(actionTitle)
                .font(.headline)
                .foregroundStyle(isActive ? Palette.ink : .white.opacity(0.5))
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(flow.step == .connected ? Palette.mint : Palette.lavender)
        .disabled(!isActive)
        .accessibilityIdentifier("onboarding-action")
    }

    private var isActive: Bool { flow.step != .signIn || flow.canConnect || flow.isBusy }

    private var actionTitle: String {
        switch flow.step {
        case .welcome: "Los geht’s"
        case .signIn: flow.isBusy ? (flow.needsSignIn ? "Wird verbunden …" : "Wird abgeglichen …") : flow.needsSignIn ? "Anmelden" : "Erneut versuchen"
        case .connected: "Fertig"
        }
    }

    // MARK: Actions

    private func act() {
        switch flow.step {
        case .welcome: flow.start()
        case .signIn: connect()
        case .connected: leave()
        }
    }

    private func connect() {
        guard flow.canConnect else { return }
        focus = nil
        Task { await flow.connect() }
    }

    private func leave() {
        guard !isLeaving else { return }
        guard !reducesMotion else { return onFinish() }
        withAnimation(.easeOut(duration: 0.18)) { isLeaving = true }
        director.enter(on: flow.account.deviceKind == .iPad ? .pad : .phone)
        // While the screen comes closer, the app appears on it.
        Task {
            try? await Task.sleep(for: .seconds(0.34))
            onFinish()
        }
    }

    // MARK: The scene follows

    private func begin() {
        withAnimation { hasAppeared = true }
        let haptics = SceneHaptics()
        director.onContact = { haptics.play($0) }
        director.isStill = reducesMotion
        flow.onRefusal = { [director] in director.refuse() }
        if flow.step == .signIn {
            // Straight on with the synchronisation that is still missing.
            show(.signIn)
            director.fill(flow.progress)
            connect()
        } else if reducesMotion {
            director.welcome()
        }
    }

    private func show(_ step: Onboarding.Step) {
        switch step {
        case .welcome: director.welcome()
        case .signIn: director.lock()
        case .connected: director.open(flow.devices)
        }
        AccessibilityNotification.ScreenChanged().post()
    }

    /// In the preview the form fills itself in.
    private func typeExample() async {
        guard flow.isPreview, flow.step == .signIn else { return }
        try? await Task.sleep(for: .seconds(1.2))
        for character in PreviewAccount.email where !Task.isCancelled {
            flow.email.append(character)
            try? await Task.sleep(for: .milliseconds(38))
        }
        try? await Task.sleep(for: .milliseconds(180))
        for character in PreviewAccount.password where !Task.isCancelled {
            flow.password.append(character)
            try? await Task.sleep(for: .milliseconds(55))
        }
    }
}

// MARK: - Building blocks

/// The scene's room and the column with texts and button: on top of each other, or side by side in a
/// wide window. One layout for both, so that the form keeps its focus when the device is turned.
private struct PageLayout: Layout {
    let isWide: Bool
    let margin: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = min(isWide ? 440 : 520, (isWide ? bounds.width * 0.46 : bounds.width) - 2 * margin + (isWide ? margin : 0))
        let height = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: bounds.height)).height
        let column = ProposedViewSize(width: width, height: min(height, bounds.height))
        if isWide {
            subviews[1].place(at: CGPoint(x: bounds.minX + margin, y: bounds.midY), anchor: .leading, proposal: column)
            let start = margin + width + 16
            subviews[0].place(at: CGPoint(x: bounds.minX + start, y: bounds.minY), proposal: ProposedViewSize(width: bounds.width - start - 16, height: bounds.height))
        } else {
            subviews[1].place(at: CGPoint(x: bounds.midX, y: bounds.maxY), anchor: .bottom, proposal: column)
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: max(0, bounds.height - height)))
        }
    }
}

private struct StepText: View {
    let title: String
    let text: String?

    @ScaledMetric(relativeTo: .largeTitle) private var size = 42

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: min(size, 64), weight: .bold))
                .tracking(-1.2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding-title")
            if let text {
                Text(text)
                    .font(.body)
                    .foregroundStyle(Palette.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("onboarding-text")
            }
        }
    }
}

private extension AnyTransition {
    /// The old text is gone at once, the new one arrives when the scene leaves the eye free for it.
    static func step(delay: Double) -> AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 14)).animation(.smooth(duration: 0.5).delay(delay)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }
}

private enum Palette {
    static let background = Color(red: 0.0235, green: 0.022, blue: 0.039)
    static let lavender = Color(red: 0.776, green: 0.733, blue: 1)
    static let mint = Color(red: 0.706, green: 0.969, blue: 0.863)
    static let ink = Color(red: 0.082, green: 0.067, blue: 0.149)
    static let quiet = Color(red: 0.71, green: 0.70, blue: 0.78)
    static let warning = Color(red: 1, green: 0.72, blue: 0.48)
}

/// Felt where something in the scene touches something else.
@MainActor
private final class SceneHaptics {
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let result = UINotificationFeedbackGenerator()

    init() { soft.prepare() }

    func play(_ contact: SceneDirector.Contact) {
        switch contact {
        case .touch: soft.impactOccurred(intensity: 0.55)
        case .snap: rigid.impactOccurred(intensity: 0.75)
        case .refusal: result.notificationOccurred(.error)
        case .success: result.notificationOccurred(.success)
        }
        soft.prepare()
        rigid.prepare()
    }
}

#Preview("Einführung") {
    OnboardingView(account: PreviewAccount(deviceKind: .iPhone), isPreview: true) {}
}

import SwiftUI

/// Account, synchronisation and devices. A floating window on the iPad, a sheet on the iPhone.
struct SettingsView: View {
    /// Only on the iPhone, which carries out the day.
    var runs: RunStore?

    @Environment(SyncStore.self) private var sync: SyncStore?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isPad: Bool { horizontalSizeClass == .regular && verticalSizeClass == .regular }

    var body: some View {
        VStack(spacing: 0) {
            Text("Einstellungen")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .trailing) {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .accessibilityIdentifier("settings-close")
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 8)

            if let sync {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if sync.account == nil {
                            SignInSection(sync: sync)
                        } else {
                            SyncSection(sync: sync)
                            if runs?.unclearPlan != nil || !sync.conflicts.isEmpty { openQuestions(sync) }
                            DeviceSection(sync: sync)
                        }
                        TryoutSection(runs: runs) { dismiss() }
                        if sync.account != nil { signOut(sync) }
                    }
                    .padding(20)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(width: isPad ? 440 : nil, height: isPad ? 480 : nil)
        .presentationSizing(.fitted)
        .presentationDetents(isPad ? [.large] : [.medium, .large])
        .environment(\.locale, Locale(identifier: "de_DE"))
        .animation(.pageChange, value: sync?.account)
    }

    // MARK: Decisions

    private func openQuestions(_ sync: SyncStore) -> some View {
        SettingsGroup("Offen") {
            if let runs, runs.unclearPlan != nil {
                Choice(
                    title: "Der Tagesplan wurde ersetzt",
                    text: "Er passt nicht zu dem Tag, den du begonnen hast. Erledigtes und deine Zeiten bleiben in jedem Fall.",
                    first: ("Laufenden Tag behalten", { runs.resolveUnclearPlan(adopt: false) }),
                    second: ("Neuen Plan übernehmen", { runs.resolveUnclearPlan(adopt: true) })
                )
            }
            ForEach(sync.conflicts) { conflict in
                Choice(
                    title: conflict.title,
                    text: "Auf zwei Geräten unterschiedlich geändert. Welcher Stand soll gelten?",
                    first: ("Von diesem Gerät", { Task { await sync.resolve(conflict, keepingLocal: true) } }),
                    second: ("Vom anderen Gerät", { Task { await sync.resolve(conflict, keepingLocal: false) } })
                )
            }
        }
    }

    private func signOut(_ sync: SyncStore) -> some View {
        Button("Abmelden") { Task { await sync.signOut() } }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityHint("Deine Daten bleiben auf diesem Gerät.")
            .accessibilityIdentifier("sign-out")
    }
}

// MARK: - Synchronisation

private struct SyncSection: View {
    let sync: SyncStore

    var body: some View {
        SettingsGroup("Synchronisation") {
            // Keeps "vor 12 Sekunden" true while the window is open.
            TimelineView(.periodic(from: .now, by: 5)) { context in
                StatusRow(symbol: symbol, tint: tint, title: title, detail: detail(at: context.date))
            }
            if !sync.missingTables.isEmpty {
                Text("To-dos und Routinen bleiben vorerst auf diesem Gerät. Der Datenbank fehlt noch die Erweiterung dafür.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding([.horizontal, .bottom], 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("sync-missing")
            }
            Divider().padding(.horizontal, 16)
            Button { Task { await sync.synchronize() } } label: {
                Label(actionTitle, systemImage: isOffline ? "wifi" : "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(sync.isSyncing)
            .opacity(sync.isSyncing ? 0.5 : 1)
            .accessibilityIdentifier("sync-now")
        }
    }

    private var isOffline: Bool { sync.problem == .offline }
    private var isOpen: Bool { sync.pendingCount > 0 || !sync.conflicts.isEmpty || sync.needsUpdate }

    private var actionTitle: String {
        if sync.isSyncing { "Bitte warten" } else if sync.problem != nil { "Erneut versuchen" } else { "Jetzt synchronisieren" }
    }

    private var title: String {
        if sync.isSyncing { return "Synchronisiere …" }
        switch sync.problem {
        case .offline: return "Offline"
        case .failed: return "Synchronisation unterbrochen"
        case .signedOut, nil: break
        }
        if sync.needsUpdate { return "App-Update nötig" }
        if !sync.conflicts.isEmpty { return "Entscheidung nötig" }
        return sync.pendingCount > 0 ? "\(changes) ausstehend" : "Verbunden"
    }

    private func detail(at date: Date) -> String {
        switch sync.problem {
        case .offline:
            return sync.pendingCount > 0
                ? "\(changes) lokal gespeichert. Sobald du online bist, geht es automatisch weiter."
                : "Sobald du online bist, geht es automatisch weiter."
        case .failed(let message): return message
        case .signedOut, nil: break
        }
        if sync.needsUpdate { return "Ein Teil deiner Daten stammt von einer neueren Version der App." }
        guard let last = sync.lastSync else { return "Noch nicht synchronisiert" }
        guard date.timeIntervalSince(last) >= 5 else { return "Gerade synchronisiert" }
        return "Zuletzt \(RelativeTime.text(last, at: date)) synchronisiert"
    }

    private var changes: String { sync.pendingCount == 1 ? "1 Änderung" : "\(sync.pendingCount) Änderungen" }

    private var symbol: String {
        if isOffline { "icloud.slash" } else if sync.problem != nil { "exclamationmark.icloud" } else if isOpen { "icloud.and.arrow.up" } else { "checkmark.icloud" }
    }

    private var tint: Color { sync.problem != nil || isOpen ? .orange : .green }
}

private enum RelativeTime {
    /// "vor 3 Minuten"
    static func text(_ date: Date, at now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        return formatter.localizedString(for: date, relativeTo: max(now, date))
    }
}

private struct StatusRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .accessibilityIdentifier("sync-title")
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sync-detail")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Signing in

private struct SignInSection: View {
    let sync: SyncStore

    @State private var email = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var isBusy = false
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    private var canSignIn: Bool { !isBusy && !email.isEmpty && !password.isEmpty }

    var body: some View {
        SettingsGroup("Synchronisation") {
            StatusRow(symbol: "icloud", tint: .indigo, title: isBusy ? "Gerät wird verbunden …" : "Gerät verbinden", detail: detail)
            Divider().padding(.horizontal, 16)
            TextField("E-Mail", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .accessibilityIdentifier("sign-in-email")
            Divider().padding(.horizontal, 16)
            SecureField("Passwort", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit(signIn)
                .padding(.horizontal, 16)
                .frame(height: 48)
                .accessibilityIdentifier("sign-in-password")
        }
        .disabled(isBusy)

        VStack(alignment: .leading, spacing: 12) {
            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("sign-in-problem")
            }
            Button(action: signIn) {
                Text(isBusy ? "Bitte warten" : "Anmelden").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .tint(.indigo)
            .disabled(!canSignIn)
            .accessibilityIdentifier("sign-in")
        }
    }

    private var detail: String {
        sync.problem == .signedOut
            ? "Deine Anmeldung ist abgelaufen. Alles ist auf diesem Gerät gespeichert."
            : "Mit deinem persönlichen Konto anmelden, um den Tagesplan abzugleichen."
    }

    private func signIn() {
        guard canSignIn else { return }
        focus = nil
        isBusy = true
        problem = nil
        Task {
            do {
                try await sync.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
                password = ""
            } catch {
                problem = SignInProblem.text(for: error)
            }
            isBusy = false
        }
    }
}

// MARK: - Devices

private struct DeviceSection: View {
    let sync: SyncStore

    @Environment(PCStore.self) private var pcs: PCStore?

    var body: some View {
        SettingsGroup("Meine Geräte") {
            row(sync.deviceName, sync.deviceKind) { Text("Dieses Gerät") }
            ForEach(sync.otherDevices) { device in
                Divider().padding(.horizontal, 16)
                row(device.name, device.kind) {
                    if sync.problem != nil {
                        Text("Status unbekannt")
                    } else if device.isConnected {
                        HStack(spacing: 6) {
                            Circle().fill(.green).frame(width: 7, height: 7)
                            Text("Verbunden")
                        }
                    } else {
                        Text("Zuletzt gesehen \(RelativeTime.text(device.seenAt, at: .now))")
                    }
                }
            }
            ForEach(pcs?.pcs ?? []) { pc in
                let status = pcs?.status(of: pc) ?? .unknown
                Divider().padding(.horizontal, 16)
                row(pc.name, symbol: "desktopcomputer", identifier: "PC") {
                    HStack(spacing: 6) {
                        if status == .ready || status == .locked { Circle().fill(status.tint).frame(width: 7, height: 7) }
                        Text(status.title)
                    }
                }
            }
        }
        .task { await pcs?.look() }
    }

    private func row(_ name: String, _ kind: DeviceValue.Kind, @ViewBuilder status: () -> some View) -> some View {
        row(name, symbol: kind == .iPad ? "ipad" : "iphone", identifier: kind.rawValue, status: status)
    }

    private func row(_ name: String, symbol: String, identifier: String, @ViewBuilder status: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            Text(name).lineLimit(1)
            Spacer(minLength: 12)
            status()
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("device-\(identifier)")
    }
}

// MARK: - Building blocks

/// The example day beside a real one, and the introduction once more.
private struct TryoutSection: View {
    var runs: RunStore?
    let onStart: () -> Void

    @Environment(Setup.self) private var setup: Setup?

    var body: some View {
        SettingsGroup("Ausprobieren") {
            if let runs, runs.run?.isExample != true {
                row("Beispieltag testen", runs.canStartExample
                    ? "Bleibt auf diesem iPhone. Dein eigener Tag ändert sich nicht."
                    : "Geht erst, wenn dein laufender Block oder deine Pause beendet ist.") {
                    withAnimation(.pageChange) { runs.startExample() }
                    onStart()
                }
                .disabled(!runs.canStartExample)
                .accessibilityIdentifier("start-example")
                Divider().padding(.horizontal, 16)
            }
            row("Einführung ansehen", "Als Vorschau mit Beispieldaten. Konto und Pläne bleiben unberührt.") {
                onStart()
                withAnimation(.easeInOut(duration: 0.3)) { setup?.isPreviewing = true }
            }
            .accessibilityIdentifier("preview-onboarding")
        }
    }

    private func row(_ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 12)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .background(.fill.quaternary, in: .rect(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct Choice: View {
    let title: String
    let text: String
    let first: (title: String, action: () -> Void)
    let second: (title: String, action: () -> Void)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                Button(action: first.action) { Text(first.title).frame(maxWidth: .infinity) }
                    .accessibilityIdentifier("choice-first")
                Button(action: second.action) { Text(second.title).frame(maxWidth: .infinity) }
                    .accessibilityIdentifier("choice-second")
            }
            .buttonStyle(.bordered)
            .tint(.indigo)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}

private extension SyncConflict {
    var title: String {
        switch table {
        case .plans: "Tagesplan · \(CalendarDay(id: key)?.title ?? key)"
        case .runs: "Tagesverlauf · \(CalendarDay(id: key)?.title ?? key)"
        case .activities: "Aktivität"
        case .workspaces: "Workspace"
        case .templates: "Tagesvorlage"
        case .devices: "Gerät"
        case .todos: "To-do"
        case .routines, .routineCompletions: "Routine"
        }
    }
}

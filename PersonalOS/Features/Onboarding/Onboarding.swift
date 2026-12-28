import Foundation

/// What the onboarding needs from an account. The preview has one of its own.
@MainActor
protocol OnboardingAccount: AnyObject {
    var isSignedIn: Bool { get }
    /// The server and this device have been in step since this account was opened.
    var isConfirmed: Bool { get }
    var problem: SyncStore.Problem? { get }
    var deviceKind: DeviceValue.Kind { get }
    var otherDevices: [SyncStore.Device] { get }
    /// Includes the first synchronisation.
    func signIn(email: String, password: String) async throws
    func synchronize() async
}

extension SyncStore: OnboardingAccount {
    var isSignedIn: Bool { account != nil }
}

/// Three steps: welcome, signing in, connected.
@MainActor
@Observable
final class Onboarding {
    enum Step: Int { case welcome, signIn, connected }

    private(set) var step = Step.welcome
    var email = ""
    var password = ""
    private(set) var isBusy = false
    private(set) var problem: String?
    /// Signing in is still to be done, not only the synchronisation.
    private(set) var needsSignIn: Bool
    let isPreview: Bool

    @ObservationIgnored let account: any OnboardingAccount
    /// What the scene does about it.
    @ObservationIgnored var onRefusal: () -> Void = {}

    init(account: any OnboardingAccount, isPreview: Bool = false) {
        self.account = account
        self.isPreview = isPreview
        needsSignIn = !account.isSignedIn
        // Signed in last time, but the first synchronisation is still missing.
        if account.isSignedIn { step = .signIn }
    }

    var canConnect: Bool { !isBusy && (!needsSignIn || !email.isEmpty && !password.isEmpty) }

    /// How far the form is, from 0 to 3.
    var progress: Int {
        if !needsSignIn { return 3 }
        let address = email.trimmingCharacters(in: .whitespaces).split(separator: "@", omittingEmptySubsequences: false)
        let hasEmail = address.count == 2 && address.allSatisfy { !$0.isEmpty }
        return hasEmail && !password.isEmpty ? 3 : hasEmail || !password.isEmpty ? 1 : 0
    }

    func start() {
        guard step == .welcome else { return }
        step = .signIn
    }

    /// Signs in and synchronises. After a failed synchronisation only the latter is repeated.
    func connect() async {
        guard step == .signIn, canConnect else { return }
        isBusy = true
        problem = nil
        do {
            if !needsSignIn, account.isSignedIn {
                await account.synchronize()
            } else {
                try await account.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            }
            isBusy = false
            if !confirm() { fail(text(for: account.problem)) }
        } catch {
            isBusy = false
            fail(SignInProblem.text(for: error))
        }
    }

    /// Success is only what the server has confirmed for this account. Also when a repetition in the
    /// background was faster than the user.
    @discardableResult
    func confirm() -> Bool {
        guard step == .signIn, !isBusy, account.isSignedIn, account.isConfirmed else { return false }
        password = ""
        problem = nil
        step = .connected
        return true
    }

    private func fail(_ text: String) {
        problem = text
        needsSignIn = !account.isSignedIn
        onRefusal()
    }

    private func text(for problem: SyncStore.Problem?) -> String {
        switch problem {
        case .offline: "Du bist angemeldet, aber gerade offline. Der Abgleich geht weiter, sobald du verbunden bist."
        case .signedOut: "Die Anmeldung ist abgelaufen. Melde dich noch einmal an."
        case .failed(let message): "Du bist angemeldet, aber der Abgleich hat nicht geklappt: \(message)"
        case nil: "Du bist angemeldet, aber der Abgleich hat nicht geklappt."
        }
    }

    // MARK: What is known about the devices

    private var counterpart: SyncStore.Device? {
        account.otherDevices.first { $0.kind != account.deviceKind }
    }

    var devices: SceneDirector.Devices {
        counterpart != nil ? .both : account.deviceKind == .iPad ? .pad : .phone
    }

    /// Only what this device can know. The other one counts as connected while the server reports it.
    var summary: String {
        let isPad = account.deviceKind == .iPad
        let own = isPad ? "iPad" : "iPhone", other = isPad ? "iPhone" : "iPad"
        guard let counterpart else {
            return isPad
                ? "Dieses iPad ist abgeglichen. Melde dich auch auf dem iPhone an, damit es dich durch den Tag begleitet."
                : "Dieses iPhone ist abgeglichen. Melde dich auch auf dem iPad an, um dort deinen Tag zu planen."
        }
        return counterpart.isConnected
            ? "Dein \(own) und dein \(other) sind miteinander verbunden."
            : "Dieses \(own) ist abgeglichen. Dein \(other) gehört zum selben Konto."
    }
}

/// Why signing in didn't work, in the settings and in the onboarding.
enum SignInProblem {
    static func text(for error: any Error) -> String {
        switch error as? SyncError {
        case .wrongCredentials: "E-Mail oder Passwort stimmt nicht."
        case .offline: "Keine Verbindung. Versuch es noch einmal, sobald du online bist."
        case .rejected(let message): "Anmelden nicht möglich: \(message)"
        default: "Anmelden nicht möglich. Versuch es noch einmal."
        }
    }
}

/// Stands in for the account in the preview. Knows no server, and nothing the user types gets here.
@MainActor
final class PreviewAccount: OnboardingAccount {
    static let email = "beispiel@example.com", password = "beispiel12"

    private(set) var isSignedIn = false
    let problem: SyncStore.Problem? = nil
    let deviceKind: DeviceValue.Kind

    var isConfirmed: Bool { isSignedIn }

    init(deviceKind: DeviceValue.Kind) { self.deviceKind = deviceKind }

    var otherDevices: [SyncStore.Device] {
        let kind: DeviceValue.Kind = deviceKind == .iPad ? .iPhone : .iPad
        return [SyncStore.Device(id: "preview", name: kind.rawValue, kind: kind, seenAt: .now, isConnected: true)]
    }

    func signIn(email: String, password: String) async throws {
        // About as long as the server takes.
        try await Task.sleep(for: .seconds(1.3))
        isSignedIn = true
    }

    func synchronize() async {}
}

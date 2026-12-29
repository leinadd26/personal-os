import Foundation

/// Whether this device has been set up. Kept on the device only.
@MainActor
@Observable
final class Setup {
    enum Stage {
        /// Looking for a stored session.
        case checking
        case running
        case done
    }

    private(set) var stage: Stage
    /// Shows the introduction again, without an account or data being touched.
    var isPreviewing = false

    /// `nil` keeps nothing, for tests.
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var hasStarted: Bool
    private static let key = "setup", started = "started", finished = "done"

    /// - Parameter hasData: the app was already in use here before there was a setup.
    init(defaults: UserDefaults?, hasData: Bool) {
        self.defaults = defaults
        let state = defaults?.string(forKey: Self.key)
        hasStarted = state == Self.started
        stage = state == Self.finished || state == nil && hasData ? .done : .checking
        if stage == .done, state == nil { defaults?.set(Self.finished, forKey: Self.key) }
    }

    /// A device with a session doesn't need to be set up. Unless the setup was left halfway: then the
    /// first synchronisation may still be missing.
    func decide(hasSession: () async -> Bool) async {
        guard stage == .checking else { return }
        let isSignedIn = await hasSession()
        guard stage == .checking else { return }
        if isSignedIn, !hasStarted { return finish() }
        hasStarted = true
        defaults?.set(Self.started, forKey: Self.key)
        stage = .running
    }

    func finish() {
        stage = .done
        defaults?.set(Self.finished, forKey: Self.key)
    }

    /// Whether an earlier version has stored anything.
    static func hasData(in folder: URL = .applicationSupportDirectory) -> Bool {
        ["Plans", "Runs", "Library", "Sync", "Todos"].contains { name in
            let files = try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: name).path)
            return files?.isEmpty == false
        }
    }
}

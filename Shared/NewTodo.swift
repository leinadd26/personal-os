import AppIntents

/// Opens the quick entry. Used by the control for the Action Button, the lock screen and Control
/// Center. Belongs to both targets, so that the system carries it out inside the app.
struct NewTodoIntent: AppIntent {
    static let title: LocalizedStringResource = "Neues To-do"
    static let description = IntentDescription("Öffnet die Schnelleingabe von Personal OS.")
    /// The system asks to unlock first, where that is needed.
    static let openAppWhenRun = true

    /// Set by the app. A request that arrives earlier, on a cold start, waits for it.
    @MainActor private static var handler: (@MainActor () -> Void)?
    @MainActor private static var isWaiting = false

    @MainActor static func connect(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        if isWaiting {
            isWaiting = false
            handler()
        }
    }

    @MainActor func perform() async throws -> some IntentResult {
        if let handler = Self.handler { handler() } else { Self.isWaiting = true }
        return .result()
    }
}

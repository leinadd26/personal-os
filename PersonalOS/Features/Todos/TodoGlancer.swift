import WidgetKit

/// Keeps the widget on the lock screen up to date.
@MainActor
final class TodoGlancer {
    private var shown: TodoGlance?
    private let write: (TodoGlance) -> Bool
    private let reload: () -> Void

    init(
        write: @escaping (TodoGlance) -> Bool = TodoGlanceNote.write,
        reload: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: TodoGlance.widgetKind) }
    ) {
        self.write = write
        self.reload = reload
    }

    /// Only real changes reach the system, because it counts how often a widget is drawn.
    func update(_ todos: TodoStore) {
        let glance = todos.glance
        guard glance != shown, write(glance) else { return }
        shown = glance
        reload()
    }
}

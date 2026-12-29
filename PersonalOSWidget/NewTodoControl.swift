import SwiftUI
import WidgetKit

/// One control for all three places. The user puts it there in the system's own settings.
struct NewTodoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.leinadd26.personalos.new-todo") {
            ControlWidgetButton(action: NewTodoIntent()) {
                Label("Neues To-do", systemImage: "checklist")
            }
        }
        .displayName("Neues To-do")
        .description("Öffnet sofort die Eingabe für ein neues To-do.")
    }
}

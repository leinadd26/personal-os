import SwiftUI
import WidgetKit

/// Today's to-dos on the lock screen. A tap opens the list, where they are ticked off.
struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodoGlance.widgetKind, provider: TodoProvider()) { entry in
            TodoGlanceView(reading: entry.reading, day: entry.day, yesterday: entry.yesterday)
                .containerBackground(for: .widget) {}
                .widgetURL(TodoLink.list)
        }
        .configurationDisplayName("To-dos")
        .description("Die offenen Aufgaben von heute. Ein Tipp öffnet die Liste.")
        .supportedFamilies([.accessoryRectangular])
        // The system's margins take 16 of 72 points in height. Three lines need them.
        .contentMarginsDisabled()
    }
}

private struct TodoWidgetEntry: TimelineEntry {
    let date: Date
    let reading: TodoGlanceNote.Reading

    var day: String { Self.id(date) }
    var yesterday: String { Self.id(Calendar.gregorian.date(byAdding: .day, value: -1, to: date) ?? date) }

    private static func id(_ date: Date) -> String {
        let parts = Calendar.gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

private struct TodoProvider: TimelineProvider {
    /// Drawn without its words by the system.
    func placeholder(in context: Context) -> TodoWidgetEntry { TodoWidgetEntry(date: .now, reading: .glance(TodoGlance())) }

    func getSnapshot(in context: Context, completion: @escaping (TodoWidgetEntry) -> Void) {
        // Never anything made up, not even in the gallery.
        completion(TodoWidgetEntry(date: .now, reading: TodoGlanceNote.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodoWidgetEntry>) -> Void) {
        let reading = TodoGlanceNote.read(), now = Date.now
        // The app asks for a new timeline after every change. In between only the day turns.
        let midnights = (1...7).compactMap { Calendar.gregorian.date(byAdding: .day, value: $0, to: Calendar.gregorian.startOfDay(for: now)) }
        let entries = ([now] + midnights).map { TodoWidgetEntry(date: $0, reading: reading) }
        guard case .glance = reading else {
            return completion(Timeline(entries: Array(entries.prefix(1)), policy: .after(now.addingTimeInterval(900))))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private extension Calendar {
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }
}

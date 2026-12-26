import Foundation

/// Local sample data. Workspaces become their own feature later.
enum SampleCatalog {
    static let productiveActivities = [
        Activity(id: "coding", name: "Programmieren", symbol: "laptopcomputer"),
        Activity(id: "learning", name: "Lernen", symbol: "graduationcap"),
        Activity(id: "reading", name: "Lesen", symbol: "book"),
        Activity(id: "household", name: "Haushalt", symbol: "house"),
    ]

    static let sportActivities = [
        Activity(id: "strength", name: "Krafttraining", symbol: "dumbbell"),
        Activity(id: "swimming", name: "Schwimmen", symbol: "figure.pool.swim"),
        Activity(id: "endurance", name: "Ausdauer", symbol: "figure.run"),
        Activity(id: "walk", name: "Spaziergang", symbol: "figure.walk"),
    ]

    static let workspaces = [
        Workspace(id: "personal-os", name: "Personal OS", symbol: "square.stack.3d.up"),
        Workspace(id: "study", name: "Studium", symbol: "books.vertical"),
        Workspace(id: "health", name: "Gesundheit", symbol: "heart"),
        Workspace(id: "home", name: "Zuhause", symbol: "house"),
    ]

    static func activities(for kind: BlockKind) -> [Activity] {
        switch kind {
        case .productive: productiveActivities
        case .sport: sportActivities
        }
    }
}

extension DayPlan {
    /// A realistic day used by previews, UI tests and screenshots.
    static func sample(day: CalendarDay = CalendarDay(.now)) -> DayPlan {
        let anchors = Anchor.newDayDefaults()
        let activity = SampleCatalog.productiveActivities
        let sport = SampleCatalog.sportActivities
        let workspace = SampleCatalog.workspaces

        return DayPlan(day: day, items: [
            .anchor(anchors[0]),
            .block(ActivityBlock(kind: .productive, activity: activity[0], workspace: workspace[0], durationMinutes: 90)),
            .block(ActivityBlock(kind: .productive, activity: activity[1], workspace: workspace[1], durationMinutes: 45)),
            .anchor(anchors[1]),
            .block(ActivityBlock(kind: .sport, activity: sport[0], workspace: workspace[2])),
            .block(ActivityBlock(kind: .productive)),
            .anchor(anchors[2]),
            .block(ActivityBlock(kind: .productive, activity: activity[2], durationMinutes: 25)),
        ])
    }
}

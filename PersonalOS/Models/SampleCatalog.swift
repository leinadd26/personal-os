import Foundation

/// Local sample data.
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

    /// 09:00 with two blocks, sport at 13:00 and an evening from 16:00.
    static func timed(day: CalendarDay = CalendarDay(.now)) -> DayPlan {
        let activity = SampleCatalog.productiveActivities, workspace = SampleCatalog.workspaces
        return DayPlan(day: day, items: [
            .anchor(Anchor(name: "Frühstück", symbol: "cup.and.saucer", start: PhaseStart(id: "09:00"))),
            .block(ActivityBlock(kind: .productive, activity: activity[0], workspace: workspace[0], durationMinutes: 90, pauseAfterMinutes: 15)),
            .block(ActivityBlock(kind: .productive, activity: activity[1], workspace: workspace[1], durationMinutes: 90)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife", start: PhaseStart(id: "13:00"))),
            .block(ActivityBlock(kind: .sport, activity: SampleCatalog.sportActivities[0])),
            .anchor(Anchor(name: "Abend", symbol: "moon", start: PhaseStart(id: "16:00"))),
            .block(ActivityBlock(kind: .productive, activity: activity[2], durationMinutes: 25)),
        ])
    }

    /// The day to try out on the iPhone. The first pause and the last block are short, so that
    /// running over can be seen after a few minutes.
    static func example(day: CalendarDay) -> DayPlan {
        let activity = SampleCatalog.productiveActivities
        let workspace = SampleCatalog.workspaces

        return DayPlan(day: day, items: [
            .anchor(Anchor(name: "Frühstück", symbol: "cup.and.saucer")),
            .block(ActivityBlock(kind: .productive, activity: activity[1], workspace: workspace[1], durationMinutes: 25, pauseAfterMinutes: 1)),
            .block(ActivityBlock(kind: .productive, activity: activity[0], workspace: workspace[0], durationMinutes: 45)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .sport, activity: SampleCatalog.sportActivities[0], pauseAfterMinutes: 10)),
            .block(ActivityBlock(kind: .productive, activity: activity[2], durationMinutes: 2)),
        ])
    }
}

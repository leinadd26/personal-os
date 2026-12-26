import Foundation

/// A ready-made day. Applying it copies everything, so the day and the template stay independent.
struct DayTemplate: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let symbol: String
    let items: [PlanItem]

    /// Fresh copies with their own identity.
    func makeItems() -> [PlanItem] {
        items.map { item in
            switch item {
            case .anchor(let anchor): .anchor(Anchor(name: anchor.name, symbol: anchor.symbol))
            case .block(let block): .block(block.duplicated())
            }
        }
    }
}

extension SampleCatalog {
    /// Local examples until the library exists.
    static let templates: [DayTemplate] = [
        DayTemplate(id: "study", name: "Lerntag", symbol: "graduationcap", items: [
            .anchor(Anchor(name: "Frühstück", symbol: "cup.and.saucer")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[1], workspace: workspaces[1], durationMinutes: 90, pauseAfterMinutes: 15)),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[1], workspace: workspaces[1], durationMinutes: 60)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[2], workspace: workspaces[1], durationMinutes: 45, pauseAfterMinutes: 30)),
            .block(ActivityBlock(kind: .sport, activity: sportActivities[3], workspace: workspaces[2])),
            .anchor(Anchor(name: "Abendessen", symbol: "moon")),
        ]),
        DayTemplate(id: "focus", name: "Projekttag", symbol: "laptopcomputer", items: [
            .anchor(Anchor(name: "Start in den Tag", symbol: "sun.max")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[0], workspace: workspaces[0], durationMinutes: 90, pauseAfterMinutes: 30)),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[0], workspace: workspaces[0], durationMinutes: 90)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[0], workspace: workspaces[0], durationMinutes: 60)),
            .block(ActivityBlock(kind: .sport, activity: sportActivities[0], workspace: workspaces[2])),
            .anchor(Anchor(name: "Feierabend", symbol: "house")),
        ]),
        DayTemplate(id: "calm", name: "Ruhiger Tag", symbol: "leaf", items: [
            .anchor(Anchor(name: "Frühstück", symbol: "cup.and.saucer")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[3], workspace: workspaces[3], durationMinutes: 45)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .sport, activity: sportActivities[3])),
            .anchor(Anchor(name: "Abendessen", symbol: "moon")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[2], durationMinutes: 25)),
        ]),
    ]
}

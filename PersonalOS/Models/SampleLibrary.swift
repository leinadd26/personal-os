import Foundation

/// The library's first contents. Written once; after that only the stored library counts.
extension SampleCatalog {
    static let library = Library(
        activities: productiveActivities.map { LibraryActivity(activity: $0, kind: .productive) }
            + sportActivities.map { LibraryActivity(activity: $0, kind: .sport) },
        workspaces: zip(workspaces, setups).map { LibraryWorkspace(workspace: $0, setup: $1) },
        templates: templates
    )

    /// In the order of `workspaces`.
    private static let setups = [
        WorkspaceSetup(
            computer: "Windows-PC",
            monitors: [
                WorkspaceMonitor(id: "1", name: "Hauptmonitor", windows: [
                    WorkspaceWindow(id: "1", title: "Onlinekurs", content: .web),
                ]),
                WorkspaceMonitor(id: "2", name: "Monitor 2", windows: [
                    WorkspaceWindow(id: "2", title: "VS Code", content: .project),
                ]),
            ],
            startItems: [
                StartItem(id: "1", title: "SwiftUI-Grundlagen", app: "Browser", content: .web, location: "https://kurs.example/swiftui/grundlagen"),
                StartItem(id: "2", title: "Personal OS", app: "VS Code", content: .project, location: "D:/Projekte/Personal OS"),
            ]
        ),
        WorkspaceSetup(
            computer: "Windows-PC",
            monitors: [
                WorkspaceMonitor(id: "1", name: "Hauptmonitor", windows: [
                    WorkspaceWindow(id: "1", title: "Vorlesung", content: .web, width: 0.6),
                    WorkspaceWindow(id: "2", title: "Notizen", content: .document, x: 0.6, width: 0.4),
                ]),
                WorkspaceMonitor(id: "2", name: "Monitor 2", windows: [
                    WorkspaceWindow(id: "3", title: "Skript", content: .document),
                ]),
            ],
            startItems: [
                StartItem(id: "1", title: "Lineare Algebra", app: "Browser", content: .web, location: "https://campus.example/lineare-algebra"),
                StartItem(id: "2", title: "Matrizen", app: "Notizen", content: .document, location: "Studium / Mathematik / Matrizen"),
                StartItem(id: "3", title: "Skript.pdf", app: "PDF-Reader", content: .document, location: "D:/Studium/Mathematik/Skript.pdf"),
            ]
        ),
        WorkspaceSetup(
            computer: "Windows-PC",
            monitors: [
                WorkspaceMonitor(id: "1", name: "Hauptmonitor", windows: [
                    WorkspaceWindow(id: "1", title: "Trainingsplan", content: .document, width: 0.5),
                    WorkspaceWindow(id: "2", title: "Übungsvideos", content: .web, x: 0.5, width: 0.5),
                ]),
            ],
            startItems: [
                StartItem(id: "1", title: "Trainingsplan", app: "Tabellen", content: .document, location: "D:/Gesundheit/Trainingsplan.xlsx"),
                StartItem(id: "2", title: "Übungsvideos", app: "Browser", content: .web, location: "https://training.example/videos"),
            ]
        ),
        WorkspaceSetup(
            computer: "Windows-PC",
            monitors: [
                WorkspaceMonitor(id: "1", name: "Hauptmonitor", windows: [
                    WorkspaceWindow(id: "1", title: "Haushaltsliste", content: .document),
                ]),
            ],
            startItems: [
                StartItem(id: "1", title: "Haushaltsliste", app: "Notizen", content: .document, location: "Zuhause / Haushaltsliste"),
            ]
        ),
    ]
}

extension SampleCatalog {
    /// What the library starts with.
    static let templates: [DayTemplate] = [
        DayTemplate(id: "study", name: "Lerntag", items: [
            .anchor(Anchor(name: "Frühstück", symbol: "cup.and.saucer")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[1], workspace: workspaces[1], durationMinutes: 90, pauseAfterMinutes: 15)),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[1], workspace: workspaces[1], durationMinutes: 60)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[2], workspace: workspaces[1], durationMinutes: 45, pauseAfterMinutes: 30)),
            .block(ActivityBlock(kind: .sport, activity: sportActivities[3], workspace: workspaces[2])),
            .anchor(Anchor(name: "Abendessen", symbol: "moon")),
        ]),
        DayTemplate(id: "focus", name: "Projekttag", items: [
            .anchor(Anchor(name: "Start in den Tag", symbol: "sun.max")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[0], workspace: workspaces[0], durationMinutes: 90, pauseAfterMinutes: 30)),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[0], workspace: workspaces[0], durationMinutes: 90)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[0], workspace: workspaces[0], durationMinutes: 60)),
            .block(ActivityBlock(kind: .sport, activity: sportActivities[0], workspace: workspaces[2])),
            .anchor(Anchor(name: "Feierabend", symbol: "house")),
        ]),
        DayTemplate(id: "calm", name: "Ruhiger Tag", items: [
            .anchor(Anchor(name: "Frühstück", symbol: "cup.and.saucer")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[3], workspace: workspaces[3], durationMinutes: 45)),
            .anchor(Anchor(name: "Mittagessen", symbol: "fork.knife")),
            .block(ActivityBlock(kind: .sport, activity: sportActivities[3])),
            .anchor(Anchor(name: "Abendessen", symbol: "moon")),
            .block(ActivityBlock(kind: .productive, activity: productiveActivities[2], durationMinutes: 25)),
        ]),
    ]
}

import SwiftUI

/// The routines on the left, the rhythm of the chosen one on the right.
struct RoutinesView: View {
    let todos: TodoStore
    let isUpright: Bool
    let onName: (NameRequest) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isCompact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        let routines = todos.routines()
        Group {
            if routines.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine Routine", systemImage: "repeat")
                } description: {
                    Text("Was regelmäßig wiederkommt, steht am richtigen Tag bei deinen To-dos.")
                } actions: {
                    Button("Routine anlegen", action: add)
                        .buttonStyle(.glassProminent)
                        .tint(.indigo)
                        .controlSize(.large)
                        .accessibilityIdentifier("add-routine")
                }
            } else {
                HStack(alignment: .top, spacing: Metrics.sidebarGap(isUpright: isUpright)) {
                    sidebar(routines).frame(width: Metrics.sidebarWidth(isUpright: isUpright))
                    if let routine = todos.currentRoutine {
                        RoutineDetail(todos: todos, routine: routine, isUpright: isUpright) { rename(routine.id) }
                            .id(routine.id)
                            .transition(.opacity)
                    }
                }
            }
        }
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: isCompact))
        .padding(.top, Metrics.navigationGap(isCompact: isCompact, isUpright: isUpright))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func sidebar(_ routines: [Routine]) -> some View {
        LibrarySidebar(
            entries: routines.map { SidebarEntry(id: $0.id.uuidString, title: $0.name, subtitle: subtitle($0), symbol: RoutineSymbol.name(for: $0.name)) },
            selection: todos.currentRoutine?.id.uuidString,
            onSelect: { id in
                afterTyping(todos.isTyping) { withAnimation(.pageChange) { UUID(uuidString: id).map(todos.select) } }
            },
            onArchive: { id in UUID(uuidString: id).map { todos.setArchived($0, true) } },
            actions: { id in if let id = UUID(uuidString: id) { RoutineActions(todos: todos, id: id) { rename(id) } } },
            footer: {
                Button(action: add) {
                    Label("Neue Routine", systemImage: "plus")
                        .foregroundStyle(.indigo)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("add-routine")
            }
        )
    }

    private func subtitle(_ routine: Routine) -> String {
        routine.isPaused ? "Pausiert" : routine.schedule.rule.title(basis: routine.schedule.basis, start: routine.schedule.start)
    }

    private func add() {
        afterTyping(todos.isTyping) {
            onName(NameRequest(title: "Neue Routine", problem: { todos.routineNameProblem($0) }, onSave: { todos.addRoutine($0) }))
        }
    }

    private func rename(_ id: UUID) {
        guard let routine = todos.book.routines[id] else { return }
        afterTyping(todos.isTyping) {
            onName(NameRequest(
                title: "Routine umbenennen",
                name: routine.name,
                problem: { todos.routineNameProblem($0, except: id) },
                onSave: { todos.renameRoutine(id, to: $0) }
            ))
        }
    }
}

/// Everything that concerns a routine as a whole. Single dates can't be skipped.
struct RoutineActions: View {
    let todos: TodoStore
    let id: UUID
    let onRename: () -> Void

    var body: some View {
        let isPaused = todos.book.routines[id]?.isPaused == true
        Button("Umbenennen", systemImage: "pencil", action: onRename)
        Button(isPaused ? "Fortsetzen" : "Pausieren", systemImage: isPaused ? "play" : "pause") {
            withAnimation(.planEdit) { todos.setPaused(id, !isPaused) }
        }
        Button("Archivieren", systemImage: "archivebox") {
            withAnimation(.planEdit) { todos.setArchived(id, true) }
        }
    }
}

/// A quiet picture for common names, otherwise the sign for coming back.
enum RoutineSymbol {
    static let fallback = "repeat"
    static let words: [(symbol: String, stems: [String])] = [
        ("shower", ["handtuch", "handtücher", "dusch", "bad putzen"]),
        ("robotic.vacuum", ["saug", "boden", "wischen"]),
        ("comb", ["klinge", "rasier", "haare", "friseur"]),
        ("bed.double", ["bett", "laken", "kissen"]),
        ("dishwasher", ["geschirr", "spülmaschine"]),
        ("washer", ["wäsche", "waschen"]),
        ("trash", ["müll", "papierkorb", "altpapier", "altglas"]),
        ("leaf", ["pflanze", "blume", "gieß", "garten"]),
        ("window.vertical.closed", ["fenster", "lüften"]),
        ("cart", ["einkauf"]),
        ("car", ["auto", "tanken"]),
        ("pills", ["tablette", "medikament", "vitamin"]),
        ("eurosign.circle", ["miete", "rechnung", "überweis", "steuer"]),
        ("externaldrive", ["backup", "datensicherung"]),
    ]

    static func name(for title: String) -> String {
        let title = title.lowercased()
        return words.first { $0.stems.contains { title.contains($0) } }?.symbol ?? fallback
    }
}

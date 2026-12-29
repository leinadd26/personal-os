import SwiftUI

/// What was archived in one section, to bring it back.
struct ArchiveSheet: View {
    let library: LibraryStore
    let todos: TodoStore
    let section: LibraryStore.Section

    @Environment(\.dismiss) private var dismiss

    private struct Entry: Identifiable {
        let id: String
        let name: String
    }

    var body: some View {
        NavigationStack {
            List {
                switch section {
                case .activities:
                    ForEach(BlockKind.allCases, id: \.self) { kind in
                        let entries = library.activities(kind, archived: true).map { Entry(id: $0.id, name: $0.name) }
                        if !entries.isEmpty {
                            Section(kind.title) { rows(entries) { library.setActivity($0, archived: false) } }
                        }
                    }
                case .workspaces:
                    rows(library.workspaces(archived: true).map { Entry(id: $0.id, name: $0.workspace.name) }) {
                        library.setWorkspace($0, archived: false)
                    }
                case .templates:
                    rows(library.templates(archived: true).map { Entry(id: $0.id, name: $0.name) }) {
                        library.setTemplate($0, archived: false)
                    }
                case .routines:
                    rows(todos.routines(archived: true).map { Entry(id: $0.id.uuidString, name: $0.name) }) { id in
                        if let id = UUID(uuidString: id) { todos.setArchived(id, false) }
                    }
                }
            }
            .overlay {
                if isEmpty {
                    ContentUnavailableView("Archiv ist leer", systemImage: "archivebox", description: Text("Was du nach links wischst, landet hier."))
                }
            }
            .navigationTitle("Archiv")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("archive-done")
                }
            }
        }
    }

    private var isEmpty: Bool {
        switch section {
        case .activities: BlockKind.allCases.allSatisfy { library.activities($0, archived: true).isEmpty }
        case .workspaces: library.workspaces(archived: true).isEmpty
        case .templates: library.templates(archived: true).isEmpty
        case .routines: todos.routines(archived: true).isEmpty
        }
    }

    private func rows(_ entries: [Entry], onRestore: @escaping (String) -> Void) -> some View {
        ForEach(entries) { entry in
            HStack {
                Text(entry.name)
                Spacer()
                Button("Reaktivieren") {
                    withAnimation(.planEdit) { onRestore(entry.id) }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(entry.name) reaktivieren")
            }
        }
    }
}

import SwiftUI

extension EnvironmentValues {
    /// Unknown until there is a real connection to the PC. Only previews and debug builds simulate it.
    @Entry var computerStatus: ComputerStatus = LaunchScenario.computerStatus
}

/// The workspaces on the left, the saved window arrangement of the chosen one on the right.
struct WorkspacesView: View {
    let library: LibraryStore
    let isUpright: Bool
    let onName: (NameRequest) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isCompact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.sidebarGap(isUpright: isUpright)) {
            LibrarySidebar(
                entries: library.workspaces().map {
                    SidebarEntry(id: $0.id, title: $0.workspace.name, symbol: $0.setup.monitors.count > 1 ? "display.2" : "display")
                },
                selection: library.selectedWorkspace?.id,
                onSelect: { id in withAnimation(.pageChange) { library.selectWorkspace(id) } },
                onArchive: { library.setWorkspace($0, archived: true) },
                actions: { actions($0) },
                footer: {}
            )
            .frame(width: Metrics.sidebarWidth(isUpright: isUpright))

            if let workspace = library.selectedWorkspace {
                WorkspaceDetail(
                    entry: workspace,
                    usedIn: library.templates(using: workspace.id).map(\.name),
                    isUpright: isUpright
                ) {
                    actions(workspace.id)
                }
                .id(workspace.id)
                .transition(.opacity)
            } else {
                ContentUnavailableView("Kein Workspace", systemImage: "display", description: Text("Alle Workspaces liegen im Archiv."))
            }
        }
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: isCompact))
        .padding(.top, Metrics.navigationGap(isCompact: isCompact, isUpright: isUpright))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func actions(_ id: String) -> some View {
        Button("Umbenennen", systemImage: "pencil") { rename(id) }
        Button("Archivieren", systemImage: "archivebox") {
            withAnimation(.planEdit) { library.setWorkspace(id, archived: true) }
        }
    }

    private func rename(_ id: String) {
        guard let entry = library.workspaces().first(where: { $0.id == id }) else { return }
        onName(NameRequest(
            title: "Workspace umbenennen",
            name: entry.workspace.name,
            problem: { library.workspaceNameProblem($0, except: id) },
            onSave: { library.renameWorkspace(id, to: $0) }
        ))
    }
}

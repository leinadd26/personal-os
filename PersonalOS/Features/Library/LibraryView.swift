import SwiftUI

/// The library: activities, workspaces and templates below the same second navigation as the planner.
struct LibraryView: View {
    let library: LibraryStore
    var todos = TodoStore()

    @State private var nameRequest: NameRequest?
    @State private var showsArchive = false
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SectionNavigation(
                items: LibraryStore.Section.allCases,
                selection: library.section,
                title: \.title,
                identifier: { "section-\($0.rawValue)" },
                onSelect: { section in
                    afterTyping(library.isTyping || todos.isTyping) {
                        withAnimation(.pageChange) { library.go(to: section) }
                    }
                }
            ) {
                if library.isUnsaved || todos.isUnsaved { UnsavedLabel() }
                archiveButton
                SettingsButton().padding(.leading, 12)
            }

            page
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { Color.pageBackground.ignoresSafeArea() }
        .sheet(item: $nameRequest) { NameSheet(request: $0) }
        .sheet(isPresented: $showsArchive) { ArchiveSheet(library: library, todos: todos, section: library.section) }
    }

    @ViewBuilder
    private var page: some View {
        // Told by the width, because the keyboard changes the height.
        let isUpright = width < 1100
        switch library.section {
        case .activities:
            ActivitiesView(library: library, isUpright: isUpright, onName: { nameRequest = $0 })
                .transition(.opacity)
        case .workspaces:
            WorkspacesView(library: library, isUpright: isUpright, onName: { nameRequest = $0 })
                .transition(.opacity)
        case .templates:
            TemplatesView(library: library, isUpright: isUpright, onName: { nameRequest = $0 })
                .transition(.opacity)
        case .routines:
            RoutinesView(todos: todos, isUpright: isUpright, onName: { nameRequest = $0 })
                .transition(.opacity)
        }
    }

    private var archiveButton: some View {
        // Out of the way while a template is being edited, but its place stays.
        let isHidden = library.section == .templates && library.isEditingTemplate
        return Button { showsArchive = true } label: {
            Label("Archiv", systemImage: "archivebox")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isHidden ? 0 : 1)
        .disabled(isHidden)
        .accessibilityHidden(isHidden)
        .accessibilityIdentifier("archive")
    }
}

private extension LibraryStore.Section {
    var title: String {
        switch self {
        case .activities: "Aktivitäten"
        case .workspaces: "Workspaces"
        case .templates: "Vorlagen"
        case .routines: "Routinen"
        }
    }
}

#if DEBUG
#Preview("Aktivitäten", traits: .landscapeLeft) {
    LibraryView(library: LibraryStore())
}

#Preview("Workspaces – PC online", traits: .landscapeLeft) {
    let library = LibraryStore()
    library.go(to: .workspaces)
    return LibraryView(library: library)
        .environment(\.computerStatus, .online)
        .environment(library)
}

#Preview("Workspaces – PC offline, Dark", traits: .landscapeLeft) {
    let library = LibraryStore()
    library.go(to: .workspaces)
    return LibraryView(library: library)
        .environment(\.computerStatus, .offline)
        .environment(library)
        .preferredColorScheme(.dark)
}

#Preview("Vorlagen", traits: .landscapeLeft) {
    let library = LibraryStore()
    library.go(to: .templates)
    return LibraryView(library: library)
        .environment(library)
}
#endif

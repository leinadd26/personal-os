import SwiftUI

/// The templates on the left, the complete plan of the chosen one on the right. Editing uses the
/// planner's own page: the list leaves, and the same timeline glides to where a day has it.
struct TemplatesView: View {
    let library: LibraryStore
    let isUpright: Bool
    let onName: (NameRequest) -> Void

    @State private var asksToDiscard = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var isEditing: Bool { library.isEditingTemplate }

    var body: some View {
        ZStack(alignment: .top) {
            if let template = library.selectedTemplate {
                PlanPage(
                    store: library.store(for: template),
                    isUpright: isUpright,
                    leadingInset: isEditing ? 0 : Metrics.sidebarWidth(isUpright: isUpright) + Metrics.sidebarGap(isUpright: isUpright)
                ) {
                    header(template)
                }
                .id(template.id)
                .transition(.opacity)
            } else {
                ContentUnavailableView("Keine Vorlage", systemImage: "list.clipboard", description: Text("Lege links eine neue Vorlage an oder hole eine aus dem Archiv."))
            }
            sidebar
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .alert("Änderungen verwerfen?", isPresented: $asksToDiscard) {
            Button("Verwerfen", role: .destructive) {
                withAnimation(.planTransition) { library.discardDraft() }
            }
            Button("Weiter bearbeiten", role: .cancel) {}
        } message: {
            Text("Die Vorlage „\(library.selectedTemplate?.name ?? "")“ bleibt dann so, wie sie zuletzt gespeichert war.")
        }
    }

    private func header(_ template: DayTemplate) -> some View {
        PlanHeader(
            title: template.name,
            isUpright: isUpright,
            back: isEditing ? HeaderBack(title: "Zurück zu Vorlagen", identifier: "back-to-templates") { leaveEditor(template) } : nil
        ) {
            if !isEditing {
                MoreMenu { actions(template.id) }
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92)),
                        // Out of the way before the button beside it can come back.
                        removal: .opacity.animation(.easeOut(duration: 0.1))
                    ))
            }
            PlanModeButton(isPlanning: isEditing, finishTitle: "Speichern", editTitle: "Vorlage bearbeiten", identifier: "template-mode") {
                if isEditing {
                    afterTyping(library.isTyping) {
                        withAnimation(.planTransition) { library.saveDraft() }
                    }
                } else {
                    withAnimation(.planTransition) { library.startEditing(template.id) }
                }
            }
        }
    }

    /// The container stays, so that only the list itself moves.
    private var sidebar: some View {
        HStack(spacing: 0) {
            if !isEditing {
                LibrarySidebar(
                    entries: library.templates().map {
                        SidebarEntry(id: $0.id, title: $0.name, subtitle: .blockCount($0.blockCount), symbol: "list.clipboard")
                    },
                    selection: library.selectedTemplate?.id,
                    onSelect: { id in withAnimation(.pageChange) { library.selectTemplate(id) } },
                    onArchive: { library.setTemplate($0, archived: true) },
                    actions: { actions($0) },
                    footer: { addButton }
                )
                .frame(width: Metrics.sidebarWidth(isUpright: isUpright))
                .transition(.sidebar)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: isCompact))
        .padding(.top, Metrics.navigationGap(isCompact: isCompact, isUpright: isUpright))
    }

    private var addButton: some View {
        Button {
            onName(NameRequest(
                title: "Neue Vorlage",
                problem: { library.templateNameProblem($0) },
                onSave: { library.addTemplate($0) }
            ))
        } label: {
            Label {
                Text("Neue Vorlage")
            } icon: {
                Image(systemName: "plus").frame(width: 28)
            }
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("add-template")
    }

    @ViewBuilder
    private func actions(_ id: String) -> some View {
        Button("Umbenennen", systemImage: "pencil") { rename(id) }
        Button("Duplizieren", systemImage: "plus.square.on.square") {
            withAnimation(.pageChange) { library.duplicateTemplate(id) }
        }
        Button("Archivieren", systemImage: "archivebox") {
            withAnimation(.planEdit) { library.setTemplate(id, archived: true) }
        }
    }

    private func rename(_ id: String) {
        guard let template = library.templates().first(where: { $0.id == id }) else { return }
        onName(NameRequest(
            title: "Vorlage umbenennen",
            name: template.name,
            problem: { library.templateNameProblem($0, except: id) },
            onSave: { library.renameTemplate(id, to: $0) }
        ))
    }

    private func leaveEditor(_ template: DayTemplate) {
        afterTyping(library.isTyping) {
            if library.hasUnsavedDraft(of: template.id) {
                asksToDiscard = true
            } else {
                withAnimation(.planTransition) { library.discardDraft() }
            }
        }
    }
}

private extension AnyTransition {
    /// Gone before the timeline arrives, and back only after it has made room.
    static var sidebar: AnyTransition {
        .offset(x: -60).combined(with: .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.2)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        ))
    }
}

import Foundation

/// Activities, workspaces and templates, what the library page shows, and the open template draft.
@MainActor
@Observable
final class LibraryStore {
    enum Section: String, CaseIterable, Identifiable {
        case activities
        case workspaces
        case templates
        case routines

        var id: Self { self }
    }

    private(set) var library: Library
    private(set) var section = Section.activities
    /// The latest change could not be written yet.
    private(set) var isUnsaved = false

    private var chosenWorkspace: String?
    private var chosenTemplate: String?

    /// Templates are shown and edited by the same store as days.
    @ObservationIgnored private var stores: [String: DayStore] = [:]
    @ObservationIgnored private let archive: any LibraryStorage
    /// Called after every change.
    @ObservationIgnored var onChange: (() -> Void)?

    /// - Parameter samples: written only if nothing has been stored yet.
    init(archive: any LibraryStorage = LibraryArchive.none, samples: Library = SampleCatalog.library) {
        self.archive = archive
        if let stored = archive.load() {
            library = stored
        } else {
            library = samples
            persist()
        }
        if let draft = library.draft, !templates().contains(where: { $0.id == draft.templateID }) {
            library.draft = nil
        }
        chosenTemplate = library.draft?.templateID
    }

    func go(to section: Section) {
        guard section != self.section else { return }
        leaveOpenInput()
        self.section = section
    }

    private func persist() {
        do {
            try archive.save(library)
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
        onChange?()
    }

    func retrySaving() {
        if isUnsaved { persist() }
    }

    // MARK: Names

    /// Why a name cannot be used, or `nil`. Archived names stay taken, so bringing one back never collides.
    private func problem(_ name: String, among others: [(name: String, isArchived: Bool)]) -> NameProblem? {
        let name = name.trimmed
        guard !name.isEmpty else { return .empty }
        guard let other = others.first(where: { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) else { return nil }
        return other.isArchived ? .archived : .taken
    }

    // MARK: Activities

    func activities(_ kind: BlockKind, archived: Bool = false) -> [Activity] {
        library.activities.filter { $0.kind == kind && $0.isArchived == archived }.map(\.activity)
    }

    /// The activity under its present name. Falls back to the plan's own copy.
    func current(_ activity: Activity) -> Activity {
        library.activities.first { $0.id == activity.id }?.activity ?? activity
    }

    func activityNameProblem(_ name: String, kind: BlockKind, except id: String? = nil) -> NameProblem? {
        problem(name, among: library.activities.filter { $0.kind == kind && $0.id != id }.map { ($0.activity.name, $0.isArchived) })
    }

    func addActivity(_ name: String, kind: BlockKind) {
        guard activityNameProblem(name, kind: kind) == nil else { return }
        let activity = Activity(id: UUID().uuidString, name: name.trimmed, symbol: kind.symbol)
        library.activities.append(LibraryActivity(activity: activity, kind: kind))
        persist()
    }

    func renameActivity(_ id: String, to name: String) {
        guard let index = library.activities.firstIndex(where: { $0.id == id }),
              activityNameProblem(name, kind: library.activities[index].kind, except: id) == nil else { return }
        library.activities[index].activity.name = name.trimmed
        persist()
    }

    func setActivity(_ id: String, archived: Bool) {
        guard let index = library.activities.firstIndex(where: { $0.id == id }) else { return }
        library.activities[index].isArchived = archived
        persist()
    }

    // MARK: Workspaces

    func workspaces(archived: Bool = false) -> [LibraryWorkspace] {
        library.workspaces.filter { $0.isArchived == archived }
    }

    func current(_ workspace: Workspace) -> Workspace {
        library.workspaces.first { $0.id == workspace.id }?.workspace ?? workspace
    }

    var selectedWorkspace: LibraryWorkspace? {
        let active = workspaces()
        return active.first { $0.id == chosenWorkspace } ?? active.first
    }

    func selectWorkspace(_ id: String) { chosenWorkspace = id }

    func workspaceNameProblem(_ name: String, except id: String) -> NameProblem? {
        problem(name, among: library.workspaces.filter { $0.id != id }.map { ($0.workspace.name, $0.isArchived) })
    }

    func renameWorkspace(_ id: String, to name: String) {
        guard workspaceNameProblem(name, except: id) == nil,
              let index = library.workspaces.firstIndex(where: { $0.id == id }) else { return }
        library.workspaces[index].workspace.name = name.trimmed
        persist()
    }

    func setWorkspace(_ id: String, archived: Bool) {
        guard let index = library.workspaces.firstIndex(where: { $0.id == id }) else { return }
        library.workspaces[index].isArchived = archived
        persist()
    }

    /// Active templates with a block that uses the workspace.
    func templates(using workspaceID: String) -> [DayTemplate] {
        templates().filter { $0.items.contains { $0.block?.workspace?.id == workspaceID } }
    }

    // MARK: Templates

    func templates(archived: Bool = false) -> [DayTemplate] {
        library.templates.filter { $0.isArchived == archived }
    }

    var selectedTemplate: DayTemplate? {
        let active = templates()
        return active.first { $0.id == chosenTemplate } ?? active.first
    }

    func selectTemplate(_ id: String) {
        // While one is being edited, it stays on screen.
        guard library.draft == nil else { return }
        chosenTemplate = id
    }

    func templateNameProblem(_ name: String, except id: String? = nil) -> NameProblem? {
        problem(name, among: library.templates.filter { $0.id != id }.map { ($0.name, $0.isArchived) })
    }

    /// Copies the items, so the source stays independent. Without items: the default anchors.
    @discardableResult
    func addTemplate(_ name: String, items: [PlanItem] = DayPlan.newDay().items) -> DayTemplate? {
        guard templateNameProblem(name) == nil else { return nil }
        let template = DayTemplate(id: UUID().uuidString, name: name.trimmed, items: items.copies())
        library.templates.append(template)
        if library.draft == nil { chosenTemplate = template.id }
        persist()
        return template
    }

    func renameTemplate(_ id: String, to name: String) {
        guard templateNameProblem(name, except: id) == nil, let index = templateIndex(id) else { return }
        library.templates[index].name = name.trimmed
        persist()
    }

    func duplicateTemplate(_ id: String) {
        guard let index = templateIndex(id) else { return }
        let original = library.templates[index]
        var name = "\(original.name) Kopie", number = 2
        while templateNameProblem(name) != nil {
            name = "\(original.name) Kopie \(number)"
            number += 1
        }
        let copy = DayTemplate(id: UUID().uuidString, name: name, items: original.makeItems())
        library.templates.insert(copy, at: index + 1)
        selectTemplate(copy.id)
        persist()
    }

    func setTemplate(_ id: String, archived: Bool) {
        guard library.draft?.templateID != id, let index = templateIndex(id) else { return }
        library.templates[index].isArchived = archived
        persist()
    }

    /// Replaces the contents of a template with copies. An open draft of the same template ends;
    /// ask first if `hasUnsavedDraft(of:)`.
    func updateTemplate(_ id: String, items: [PlanItem]) {
        guard let index = templateIndex(id) else { return }
        library.templates[index].items = items.copies()
        if library.draft?.templateID == id { library.draft = nil }
        stores[id]?.reset(to: library.templates[index].items, mode: .overview)
        persist()
    }

    private func templateIndex(_ id: String) -> Int? {
        library.templates.firstIndex { $0.id == id }
    }

    // MARK: Editing a template

    var isEditingTemplate: Bool { library.draft != nil }

    /// Also counts a name that is still being typed.
    func hasUnsavedDraft(of id: String) -> Bool {
        guard let draft = library.draft, draft.templateID == id, let index = templateIndex(id) else { return false }
        commitOpenInput()
        return library.draft?.items != library.templates[index].items
    }

    /// The one store of a template, the same while looking and while editing.
    func store(for template: DayTemplate) -> DayStore {
        if let store = stores[template.id] { return store }
        let draft = library.draft?.templateID == template.id ? library.draft : nil
        let store = DayStore(
            plan: DayPlan(items: draft?.items ?? template.items),
            mode: draft == nil ? .overview : .planning,
            isTemplate: true
        )
        store.onChange = { [weak self] in self?.keepDraft(of: template.id, $0) }
        stores[template.id] = store
        return store
    }

    private func keepDraft(of id: String, _ store: DayStore) {
        guard library.draft?.templateID == id else { return }
        library.draft?.items = store.plan.items
        persist()
    }

    func startEditing(_ id: String) {
        guard library.draft == nil, let index = templateIndex(id) else { return }
        let template = library.templates[index]
        chosenTemplate = id
        library.draft = TemplateDraft(templateID: id, items: template.items)
        store(for: template).reset(to: template.items, mode: .planning)
        persist()
    }

    func saveDraft() {
        commitOpenInput()
        guard let draft = library.draft, let index = templateIndex(draft.templateID) else { return }
        library.templates[index].items = draft.items
        endEditing(library.templates[index])
    }

    func discardDraft() {
        guard let draft = library.draft, let index = templateIndex(draft.templateID) else { return }
        endEditing(library.templates[index])
    }

    private func endEditing(_ template: DayTemplate) {
        library.draft = nil
        store(for: template).reset(to: template.items, mode: .overview)
        persist()
    }

    // MARK: From other devices

    /// Known entries keep their place, new ones come last.
    func adopt(_ activity: LibraryActivity) {
        library.activities.put(activity)
        persist()
    }

    /// The window arrangement does not travel, so an unknown workspace comes without one.
    func adopt(_ workspace: Workspace, isArchived: Bool) {
        let setup = library.workspaces.first { $0.id == workspace.id }?.setup ?? WorkspaceSetup(computer: "PC", monitors: [], startItems: [])
        library.workspaces.put(LibraryWorkspace(workspace: workspace, setup: setup, isArchived: isArchived))
        persist()
    }

    /// An open draft of the same template stays.
    func adopt(_ template: DayTemplate) {
        library.templates.put(template)
        if library.draft?.templateID != template.id { stores[template.id]?.reset(to: template.items, mode: .overview) }
        persist()
    }

    // MARK: Open input

    var isTyping: Bool { stores.values.contains { $0.renaming != nil } }

    func commitOpenInput() {
        stores.values.forEach { $0.commitRenaming() }
    }

    private func leaveOpenInput() {
        commitOpenInput()
        stores.values.forEach { $0.dismissUndo() }
    }
}

enum NameProblem: Equatable {
    case empty
    case taken
    case archived

    /// An empty field explains itself.
    var message: String? {
        switch self {
        case .empty: nil
        case .taken: "Diesen Namen gibt es schon."
        case .archived: "Dieser Name liegt im Archiv und lässt sich dort reaktivieren."
        }
    }
}

private extension Array where Element: Identifiable {
    mutating func put(_ element: Element) {
        if let index = firstIndex(where: { $0.id == element.id }) { self[index] = element } else { append(element) }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

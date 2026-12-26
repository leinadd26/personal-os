import Foundation
import Testing
@testable import PersonalOS

/// The content without the identities.
private func content(_ items: [PlanItem]) -> [String] {
    items.map { item in
        switch item {
        case .anchor(let a): "\(a.name) \(a.symbol)"
        case .block(let b): "\(b.kind) \(b.activity?.id ?? "-") \(b.workspace?.id ?? "-") \(b.durationMinutes ?? 0) \(b.pauseAfterMinutes)"
        }
    }
}

@MainActor
struct LibraryStorageTests {
    private let folder = URL.temporaryDirectory.appending(path: "LibraryTests-\(UUID().uuidString)")

    private func makeLibrary() -> LibraryStore { LibraryStore(archive: LibraryArchive(folder: folder)) }

    /// Exactly what Build 18 wrote.
    private let build18 = """
    {"version":1,"status":"planned","plan":{"day":"2026-12-26","items":[
    {"anchor":{"_0":{"id":"6F9619FF-8B86-4D01-B42D-00C04FC964F1","name":"Aufstehen","symbol":"house"}}},
    {"block":{"_0":{"id":"6F9619FF-8B86-4D01-B42D-00C04FC964F2","kind":"productive","activity":{"id":"learning","name":"Lernen","symbol":"graduationcap"},"workspace":{"id":"study","name":"Studium","symbol":"books.vertical"},"durationMinutes":90,"pauseAfterMinutes":15}}},
    {"block":{"_0":{"id":"6F9619FF-8B86-4D01-B42D-00C04FC964F3","kind":"sport","pauseAfterMinutes":20}}}
    ]}}
    """

    @Test func plansOfBuild18StillLoad() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "2026-12-26.json")
        try Data(build18.utf8).write(to: file)
        let planner = PlannerStore(archive: PlanArchive(folder: folder))
        let entry = try #require(planner.entries[CalendarDay(id: "2026-12-26")!])
        #expect(entry.status == .planned)
        #expect(content(entry.plan.items) == ["Aufstehen house", "productive learning study 90 15", "sport - - 0 20"])
        // Loading writes nothing.
        #expect(try Data(contentsOf: file) == Data(build18.utf8))

        // Its links reach the new library.
        let library = LibraryStore()
        library.renameActivity("learning", to: "Vertiefen")
        let activity = try #require(entry.plan.items[1].block?.activity)
        #expect(library.current(activity).name == "Vertiefen")
    }

    @Test func everyActivityAndWorkspaceOfBuild18IsInTheLibrary() {
        #expect(Set(SampleCatalog.library.activities.map(\.id)) == ["coding", "learning", "reading", "household", "strength", "swimming", "endurance", "walk"])
        #expect(Set(SampleCatalog.library.workspaces.map(\.id)) == ["personal-os", "study", "health", "home"])
    }

    @Test func aRestartBringsEverythingBackAndAddsNoSamples() throws {
        let first = makeLibrary()
        first.addActivity("Schreiben", kind: .productive)
        first.renameActivity("walk", to: "Wandern")
        first.setActivity("reading", archived: true)
        first.renameWorkspace("study", to: "Uni")
        first.setWorkspace("home", archived: true)
        for template in first.templates() { first.setTemplate(template.id, archived: true) }

        let second = makeLibrary()
        #expect(second.library == first.library)
        #expect(second.activities(.productive).map(\.name) == ["Programmieren", "Lernen", "Haushalt", "Schreiben"])
        #expect(second.activities(.sport).last?.name == "Wandern")
        #expect(second.templates().isEmpty)
        #expect(second.templates(archived: true).count == 3)
    }

    @Test func theFirstStartWritesTheSamplesOnce() throws {
        _ = makeLibrary()
        let file = folder.appending(path: "library.json")
        let written = try Data(contentsOf: file)
        #expect(try JSONDecoder().decode(Library.self, from: written) == SampleCatalog.library)
        _ = makeLibrary()
        #expect(try Data(contentsOf: file) == written)
    }

    @Test func aDamagedLibraryIsPutAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("kaputt".utf8).write(to: folder.appending(path: "library.json"))
        #expect(makeLibrary().library == SampleCatalog.library)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let aside = try #require(files.first { $0.contains("damaged") })
        #expect(try Data(contentsOf: folder.appending(path: aside)) == Data("kaputt".utf8))
    }

    @Test func aFailedSaveIsReportedAndRepeated() throws {
        try Data().write(to: folder)
        let library = makeLibrary()
        #expect(library.isUnsaved)
        library.addActivity("Schreiben", kind: .productive)
        try FileManager.default.removeItem(at: folder)
        library.retrySaving()
        #expect(!library.isUnsaved)
        #expect(makeLibrary().activities(.productive).last?.name == "Schreiben")
    }

    @Test func anOpenDraftSurvivesARestart() throws {
        let first = makeLibrary()
        let template = try #require(first.selectedTemplate)
        first.startEditing(template.id)
        first.store(for: template).append(.sport)

        let second = makeLibrary()
        #expect(second.isEditingTemplate)
        #expect(second.selectedTemplate?.id == template.id)
        #expect(second.templates().first == template)
        let store = second.store(for: template)
        #expect(store.isPlanning)
        #expect(store.plan.items.count == template.items.count + 1)
        second.saveDraft()
        #expect(makeLibrary().templates().first?.items == store.plan.items)
    }
}

@MainActor
struct LibraryNameTests {
    private let library = LibraryStore()

    @Test func namesAreTrimmedAndUnique() {
        library.addActivity("  Schreiben ", kind: .productive)
        #expect(library.activities(.productive).last?.name == "Schreiben")
        #expect(library.activityNameProblem("schreiben", kind: .productive) == .taken)
        #expect(library.activityNameProblem("  ", kind: .productive) == .empty)
        // The other column is independent.
        #expect(library.activityNameProblem("Schreiben", kind: .sport) == nil)
        library.addActivity("Schreiben", kind: .productive)
        #expect(library.activities(.productive).count == 5)
    }

    @Test func archivedNamesStayTaken() {
        library.setActivity("reading", archived: true)
        #expect(library.activityNameProblem("Lesen", kind: .productive) == .archived)
        library.setActivity("reading", archived: false)
        // Back in its old place.
        #expect(library.activities(.productive).map(\.id) == ["coding", "learning", "reading", "household"])
    }

    @Test func anEntryMayKeepItsOwnName() {
        #expect(library.activityNameProblem("Lesen", kind: .productive, except: "reading") == nil)
        library.renameActivity("reading", to: "lesen")
        #expect(library.activities(.productive)[2].name == "lesen")
        library.renameActivity("reading", to: "Lernen")
        #expect(library.activities(.productive)[2].name == "lesen")
        #expect(library.workspaceNameProblem("Studium", except: "study") == nil)
        #expect(library.workspaceNameProblem("Studium", except: "home") == .taken)
    }
}

@MainActor
struct LibraryLinkTests {
    private let library = LibraryStore()

    @Test func archivedEntriesKeepTheirAssignments() throws {
        library.setActivity("learning", archived: true)
        library.setWorkspace("study", archived: true)
        #expect(!library.activities(.productive).contains { $0.id == "learning" })
        #expect(!library.workspaces().contains { $0.id == "study" })

        // Applying takes the archived ones over and leaves them archived.
        let day = DayStore()
        day.apply(library.templates()[0])
        let block = try #require(day.plan.items.compactMap(\.block).first)
        #expect(block.activity?.id == "learning")
        #expect(block.workspace?.id == "study")
        #expect(library.current(try #require(block.activity)).name == "Lernen")
        #expect(library.activities(.productive, archived: true).map(\.id) == ["learning"])
        // The link follows a new name.
        library.setActivity("learning", archived: false)
        library.renameActivity("learning", to: "Vertiefen")
        #expect(library.current(try #require(block.activity)).name == "Vertiefen")
    }

    @Test func theCalendarUsesPresentNames() {
        library.renameActivity("coding", to: "Entwickeln")
        let plan = DayPlan.sample()
        #expect(DaySummary(plan, current: { library.current($0) }).groups.contains { $0.name == "Entwickeln" })
    }

    @Test func usageComesFromActiveTemplates() {
        #expect(library.templates(using: "study").map(\.name) == ["Lerntag"])
        #expect(library.templates(using: "health").map(\.name) == ["Lerntag", "Projekttag"])
        library.setTemplate("study", archived: true)
        #expect(library.templates(using: "study").isEmpty)
    }

    @Test func theSelectionMovesOnWhenArchived() {
        #expect(library.selectedWorkspace?.id == "personal-os")
        library.selectWorkspace("home")
        library.setWorkspace("home", archived: true)
        #expect(library.selectedWorkspace?.id == "personal-os")
        for workspace in library.workspaces() { library.setWorkspace(workspace.id, archived: true) }
        #expect(library.selectedWorkspace == nil)
    }
}

@MainActor
struct TemplateEditingTests {
    private let library = LibraryStore()
    private var lerntag: DayTemplate { library.library.templates.first { $0.id == "study" }! }

    @Test func aNewTemplateHasTheDefaultAnchorsAndNoBlocks() throws {
        let template = try #require(library.addTemplate(" Reisetag "))
        #expect(template.name == "Reisetag")
        #expect(template.blockCount == 0)
        #expect(template.items.compactMap(\.anchor?.name) == ["Frühstück", "Mittagessen", "Abendessen"])
        #expect(library.selectedTemplate?.id == template.id)
        #expect(library.addTemplate("reisetag") == nil)
    }

    @Test func onlyBlocksAreCounted() {
        #expect(lerntag.items.count == 7)
        #expect(lerntag.blockCount == 4)
        #expect(LaunchScenario.fullTemplate.blockCount == 9)
    }

    @Test func aDraftChangesTheTemplateOnlyWhenSaved() {
        let before = lerntag
        library.startEditing("study")
        let store = library.store(for: before)
        #expect(store.isPlanning)
        #expect(!library.hasUnsavedDraft(of: "study"))
        store.append(.productive)
        #expect(library.hasUnsavedDraft(of: "study"))
        #expect(lerntag == before)
        // Other sections do not end it.
        library.go(to: .activities)
        library.go(to: .templates)
        #expect(library.isEditingTemplate)
        #expect(store.plan.items.count == 8)

        library.saveDraft()
        #expect(lerntag.blockCount == 5)
        #expect(!library.isEditingTemplate)
        #expect(store.mode == .overview)
        #expect(library.selectedTemplate?.id == "study")
    }

    @Test func discardingRestoresTheTemplate() {
        let before = lerntag
        library.startEditing("study")
        let store = library.store(for: before)
        store.remove(before.items[1].id)
        library.discardDraft()
        #expect(store.plan.items == before.items)
        #expect(store.lastRemoval == nil)
        #expect(lerntag == before)
    }

    @Test func changesTakenBackAreNoChanges() {
        library.startEditing("study")
        let store = library.store(for: lerntag)
        store.remove(lerntag.items[1].id)
        store.undoRemoval()
        #expect(!library.hasUnsavedDraft(of: "study"))
    }

    @Test func aNameStillBeingTypedCountsAndIsSaved() throws {
        library.startEditing("study")
        let store = library.store(for: lerntag)
        store.startRenaming(try #require(lerntag.items[0].anchor))
        store.typeName("Kaffee")
        #expect(library.hasUnsavedDraft(of: "study"))
        library.saveDraft()
        #expect(lerntag.items[0].anchor?.name == "Kaffee")
    }

    @Test func aDuplicateIsCompleteAndIndependent() throws {
        library.duplicateTemplate("study")
        let copy = try #require(library.selectedTemplate)
        #expect(copy.name == "Lerntag Kopie")
        #expect(content(copy.items) == content(lerntag.items))
        #expect(Set(copy.items.map(\.id)).isDisjoint(with: lerntag.items.map(\.id)))
        #expect(library.templates().map(\.name).prefix(2) == ["Lerntag", "Lerntag Kopie"])
        let original = lerntag
        library.startEditing(copy.id)
        library.store(for: copy).append(.sport)
        library.saveDraft()
        #expect(lerntag == original)
        library.duplicateTemplate("study")
        #expect(library.selectedTemplate?.name == "Lerntag Kopie 2")
    }

    @Test func savingADayCopiesItAndLeavesItAlone() throws {
        let planner = PlannerStore()
        let day = planner.store(for: planner.today)
        day.apply(SampleCatalog.templates[1])
        day.setPause(after: try #require(day.plan.items[1].block?.id), minutes: 45)
        day.toggleMode()
        let before = day.plan, entry = planner.entries[planner.today]

        let template = try #require(library.addTemplate("Mein Tag", items: day.plan.items))
        #expect(content(template.items) == content(before.items))
        #expect(Set(template.items.map(\.id)).isDisjoint(with: before.items.map(\.id)))
        library.updateTemplate("study", items: day.plan.items)
        #expect(content(lerntag.items) == content(before.items))
        #expect(lerntag.name == "Lerntag")
        #expect(day.plan == before)
        #expect(day.mode == .overview)
        #expect(planner.entries[planner.today] == entry)
    }

    @Test func plannedDaysKeepTheirContents() {
        let day = DayStore()
        day.apply(lerntag)
        let before = day.plan
        library.startEditing("study")
        library.store(for: lerntag).remove(lerntag.items[1].id)
        library.saveDraft()
        library.updateTemplate("study", items: [])
        #expect(day.plan == before)
    }

    @Test func updatingFromTheDayEndsAnOpenDraft() {
        library.startEditing("study")
        let store = library.store(for: lerntag)
        store.append(.sport)
        library.updateTemplate("study", items: DayPlan.sample().items)
        #expect(!library.isEditingTemplate)
        #expect(store.mode == .overview)
        #expect(content(store.plan.items) == content(DayPlan.sample().items))
        // A draft of another template is not affected.
        library.startEditing("focus")
        library.updateTemplate("study", items: [])
        #expect(library.isEditingTemplate)
    }

    @Test func archivedTemplatesAreNotOffered() {
        library.setTemplate("study", archived: true)
        #expect(library.templates().map(\.id) == ["focus", "calm"])
        #expect(library.selectedTemplate?.id == "focus")
        library.setTemplate("study", archived: false)
        #expect(library.templates().map(\.id) == ["study", "focus", "calm"])
        // Not while it is being edited.
        library.startEditing("study")
        library.setTemplate("study", archived: true)
        #expect(library.templates().count == 3)
    }

    @Test func aRenamedTemplateKeepsItsContents() {
        let items = lerntag.items
        library.renameTemplate("study", to: "Unitag")
        #expect(lerntag.name == "Unitag")
        #expect(lerntag.items == items)
        library.renameTemplate("study", to: "Projekttag")
        #expect(lerntag.name == "Unitag")
    }
}

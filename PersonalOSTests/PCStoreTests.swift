import Foundation
import Testing
@testable import PersonalOS

@MainActor
private final class Time {
    var now = 0.0
}

/// A phone, its server and one PC. Waiting takes no real time.
@MainActor
private final class Desk {
    let time = Time()
    let pc: MemoryPC
    let store: PCStore
    let library = LibraryStore(samples: SampleCatalog.library)
    static let account = UUID()

    init(_ state: PC = MemoryPC.desk(), _ behaviour: MemoryPC.Behaviour = .carriesOut, isMissing: Bool = false, folder: URL? = nil, delay: Duration = .milliseconds(20)) {
        pc = MemoryPC(state, behaviour: behaviour, delay: delay, isMissing: isMissing)
        let time = time
        store = PCStore(backend: MemoryBackend(isSignedIn: true, pc: pc), folder: folder, clock: { time.now }) { pause in
            await MainActor.run { time.now += pause / .seconds(1) }
            try await Task.sleep(for: .milliseconds(2))
        }
        store.open(Self.account)
    }

    var status: PCStore.Status? { store.pcs.first.map { store.status(of: $0) } }
    var active: String? { store.pcs.first.flatMap { store.active(on: $0) } }

    func finish() async throws {
        for _ in 0 ..< 2000 where store.pending != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(store.pending == nil)
    }
}

@MainActor
struct PCStoreTests {
    private func folder() -> URL { URL.temporaryDirectory.appending(path: UUID().uuidString) }

    @Test func startChangeAndRestoreAreConfirmedOneByOne() async throws {
        let desk = Desk()
        await desk.store.refresh()
        #expect(desk.status == .ready && desk.active == nil)

        #expect(desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os"))
        // Asked, but not claimed to be active.
        #expect(desk.store.pending != nil && desk.active == nil)
        try await desk.finish()
        #expect(desk.active == "personal-os" && desk.store.message == nil)
        let first = desk.pc.pc.session

        #expect(desk.store.perform(.change, on: MemoryPC.id, workspace: "study"))
        try await desk.finish()
        #expect(desk.active == "study")
        let second = desk.pc.pc.session

        #expect(desk.store.perform(.restore, on: MemoryPC.id))
        try await desk.finish()
        #expect(desk.active == nil && desk.store.message?.text == "Desktop wiederhergestellt")
        // Each one names what was active when it was asked.
        #expect(desk.pc.requests.map(\.session) == [nil, first, second])
        #expect(desk.pc.requests.map(\.revision) == [3, 1, nil])
    }

    @Test func aDoubleTapAsksOnce() async throws {
        let desk = Desk()
        await desk.store.refresh()
        #expect(desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os"))
        #expect(!desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os"))
        #expect(!desk.store.perform(.start, on: MemoryPC.id, workspace: "study"))
        try await desk.finish()
        #expect(desk.pc.requests.count == 1)
    }

    @Test(arguments: [PC.State.locked, .offline])
    func onlyAReadyPCIsAsked(state: PC.State) async {
        let desk = Desk(MemoryPC.desk(state))
        #expect(!desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os"), "Nothing was read yet")
        await desk.store.refresh()
        #expect(desk.status == (state == .locked ? .locked : .offline))
        #expect(!desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os"))
        #expect(desk.pc.requests.isEmpty)
    }

    @Test func aStatusAges() async {
        // Its last sign of life is 25 seconds old.
        let quiet = Desk(MemoryPC.desk(active: "study", age: 25))
        await quiet.store.refresh()
        #expect(quiet.status == .ready && quiet.active == "study")
        quiet.pc.isUnreachable = true
        quiet.time.now = 16
        await quiet.store.refresh()
        #expect(quiet.status == .offline && quiet.active == nil)

        // This phone has no connection, so it can't know.
        let desk = Desk(MemoryPC.desk(active: "study"))
        await desk.store.refresh()
        desk.pc.isUnreachable = true
        desk.time.now = 31
        await desk.store.refresh()
        #expect(desk.status == .unknown && desk.active == nil)
        #expect(!desk.store.perform(.keep, on: MemoryPC.id))
        desk.pc.isUnreachable = false
        await desk.store.refresh()
        #expect(desk.status == .ready && desk.active == "study")
    }

    @Test func aLostAnswerIsAskedForAndNotSentAgain() async throws {
        let desk = Desk(MemoryPC.desk(), .lostAnswer)
        await desk.store.refresh()
        desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os")
        try await desk.finish()
        #expect(desk.active == "personal-os" && desk.store.message == nil)
        #expect(desk.pc.requests.count == 1)
    }

    @Test func whatNeverArrivedIsNotMadeUpFor() async throws {
        let desk = Desk(MemoryPC.desk(), .unreachable)
        await desk.store.refresh()
        desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os")
        try await desk.finish()
        #expect(desk.store.message?.isProblem == true)
        #expect(desk.active == nil)
        for _ in 0 ..< 3 { await desk.store.refresh() }
        #expect(desk.pc.requests.count == 1 && desk.pc.pc.session == nil)
    }

    @Test func silenceStaysUnclear() async throws {
        let desk = Desk(MemoryPC.desk(), .silent)
        await desk.store.refresh()
        desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os")
        try await desk.finish()
        #expect(desk.store.message?.text == "Keine Bestätigung vom PC. Sieh dort nach, was offen ist.")
        #expect(desk.active == nil && desk.pc.requests.count == 1)
    }

    @Test func missingWindowsAreCounted() async throws {
        let desk = Desk(MemoryPC.desk(), .partial)
        await desk.store.refresh()
        desk.store.perform(.start, on: MemoryPC.id, workspace: "study")
        try await desk.finish()
        #expect(desk.store.message == .init(pc: MemoryPC.id, text: "2 von 3 Fenstern angeordnet", isProblem: true))
        #expect(desk.active == "study")
    }

    @Test func somethingChangedAtThePCMeanwhile() async throws {
        let desk = Desk()
        await desk.store.refresh()
        desk.pc.pc = MemoryPC.desk(active: "study")
        desk.store.perform(.start, on: MemoryPC.id, workspace: "personal-os")
        try await desk.finish()
        // Refused, and what is really true is read.
        #expect(desk.active == "study" && desk.store.message?.isProblem == true)
    }

    @Test func aDatabaseWithoutTheExtensionIsNamed() async {
        let desk = Desk(isMissing: true)
        await desk.store.refresh()
        #expect(desk.store.isMissing && desk.store.hasRead && desk.store.pcs.isEmpty)
        #expect(desk.store.start(linked: nil, in: desk.library) == nil)
    }

    @Test func accountsStayApartAndTheLastArrangementIsKept() async {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = Desk(MemoryPC.desk(active: "study"), folder: folder)
        await first.store.refresh()
        first.store.close()
        #expect(first.store.pcs.isEmpty && !first.store.isSignedIn)
        first.store.open(UUID())
        #expect(first.store.pcs.isEmpty)

        // The next launch, without a connection.
        let next = Desk(folder: folder)
        next.pc.isUnreachable = true
        await next.store.refresh()
        #expect(next.store.pcs.first?.previews == MemoryPC.previews)
        #expect(next.status == .unknown && next.active == nil)
    }

    @Test func theCardBeginsWithTheRightWorkspace() async {
        let desk = Desk()
        await desk.store.refresh()
        func start(_ linked: String? = nil) -> String? { desk.store.start(linked: linked, in: desk.library)?.workspace }
        #expect(start() == "personal-os")
        desk.store.choose(.init(pc: MemoryPC.id, workspace: "study"))
        #expect(start() == "study")
        #expect(start("personal-os") == "personal-os")
        // Nothing was saved for it.
        #expect(start("home") == nil)
        desk.pc.pc = MemoryPC.desk(active: "personal-os")
        await desk.store.refresh()
        #expect(start() == "personal-os")

        desk.library.setWorkspace("personal-os", archived: true)
        #expect(desk.store.entries(in: desk.library).map(\.preview.workspace) == ["study"])
        #expect(start() == "study")
        #expect(desk.pc.requests.isEmpty)
    }

    @Test func monitorsStandAsOnTheDesk() {
        func monitor(_ name: String, _ x: Double, _ y: Double) -> PCLayout.Monitor { .init(name: name, isMain: false, x: x, y: y, width: 0.5, height: 0.3, windows: []) }
        let layout = PCLayout(monitors: [monitor("rechts", 0.5, 0.05), monitor("unten", 0.2, 0.4), monitor("links", 0, 0)])
        #expect(layout.rows.map { $0.map(\.name) } == [["links", "rechts"], ["unten"]])
    }

    @Test func theServersAnswerIsRead() throws {
        let json = #"{"now":1798624800.5,"fresh":40,"pcs":[{"id":"5b0f3c1e-1111-4222-8333-444455556666","name":"PC","state":"ready","age":2.5,"workspace":null,"session":null,"isChanged":false,"canRestore":false,"previews":[{"workspace":"a","revision":2,"layout":{"monitors":[{"name":"M","isMain":true,"x":0,"y":0,"width":1,"height":0.625,"windows":[{"app":"Word","x":0,"y":0,"width":0.5,"height":1}]}]}}],"command":null}]}"#
        let overview = try JSONDecoder().decode(PCOverview.self, from: Data(json.utf8))
        #expect(overview.pcs.first?.preview(of: "a")?.layout.windowCount == 1)
        let result = try JSONDecoder().decode(PCResult?.self, from: Data(#"{"request":"x","status":"partial","reason":null,"arranged":1,"total":2}"#.utf8))
        #expect(result?.isFinal == true && result?.arranged == 1)
        #expect(try JSONDecoder().decode(PCResult?.self, from: Data("null".utf8)) == nil)
    }

    /// The server finds its function by the names of all seven values.
    @Test func aRequestNamesEveryValue() throws {
        let data = try JSONEncoder().encode(PCRequest(id: UUID(), pc: UUID(), action: .restore, askedAt: 1))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["p_request", "p_device", "p_kind", "p_workspace", "p_revision", "p_session", "p_asked_at"])
        #expect(object["p_kind"] as? String == "end_restore")
    }

    @Test func aBlockAndItsWorkspaceEndIndependently() throws {
        let day = try #require(CalendarDay(id: "2026-12-30"))
        let now = Date(timeIntervalSince1970: 1_798_624_800)
        let workspace = Workspace(id: "study", name: "Studium", symbol: "display")
        let block = ActivityBlock(kind: .productive, workspace: workspace, durationMinutes: 25, pauseAfterMinutes: 10)
        var run = try #require(DayRun(plan: DayPlan(day: day, items: [.block(block), .block(ActivityBlock(kind: .sport, durationMinutes: nil, pauseAfterMinutes: 0))]), at: now))
        #expect(run.workspaceOnPC { _ in false } == workspace)
        run.perform(.start, at: now)
        run.perform(.finish, at: now.addingTimeInterval(60))
        #expect(run.workspaceOnPC { $0 == "study" } == workspace)
        #expect(run.workspaceOnPC { _ in false } == nil)
    }
}

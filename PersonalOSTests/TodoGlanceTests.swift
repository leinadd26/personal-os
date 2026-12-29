import SwiftUI
import Testing
import XCTest
@testable import PersonalOS

private func day(_ id: String) -> CalendarDay { CalendarDay(id: id)! }

@MainActor
struct TodoGlanceTests {
    private final class Clock { var now = day("2026-12-29").date(at: ClockTime(hour: 10, minute: 26)) }
    private let clock = Clock()

    private func store() -> TodoStore { TodoStore(now: { [clock] in clock.now }) }

    @discardableResult
    private func add(_ title: String, _ date: String = "2026-12-29", _ time: String? = nil, to todos: TodoStore) -> UUID {
        let id = UUID()
        todos.adopt(Todo(id: id, title: title, day: day(date), time: time.flatMap { ClockTime(id: $0) }, createdAt: clock.now, changedAt: clock.now))
        return id
    }

    @Test func timesComeFirstThenTheRest() {
        let todos = store()
        add("Geschirrspüler ausräumen", to: todos)
        add("Staubsaugen", "2026-12-29", "15:30", to: todos)
        add("Friseur anrufen", "2026-12-29", "12:00", to: todos)
        add("Aufräumen", to: todos)
        add("Wäsche aufhängen", "2026-12-29", "13:00", to: todos)
        let expected = ["Friseur anrufen", "Wäsche aufhängen", "Staubsaugen", "Aufräumen", "Geschirrspüler ausräumen"]
        #expect(todos.glance.open(on: "2026-12-29").map(\.title) == expected)
        #expect(todos.day(todos.today).open.map(\.title) == expected, "The lists show the same order")
    }

    @Test func whatIsLeftOverJoinsTheSameOrder() {
        let todos = store()
        add("Alt ohne", "2026-12-26", to: todos)
        add("Gestern spät", "2026-12-28", "18:00", to: todos)
        add("Vorgestern", "2026-12-27", "20:00", to: todos)
        add("Gestern früh", "2026-12-28", "08:00", to: todos)
        add("Heute", to: todos)
        add("Heute früh", "2026-12-29", "07:00", to: todos)
        let list = todos.day(todos.today)
        #expect(list.open.map(\.title) == ["Vorgestern", "Gestern früh", "Gestern spät", "Heute früh", "Alt ohne", "Heute"])
        #expect(Set(list.open.map(\.id)).count == 6 && list.expected.isEmpty)
        #expect(todos.glance.open(on: todos.today.id).map(\.title) == list.open.map(\.title))
    }

    /// The widget turns to the next day while the app is closed. It has to show what the app would.
    @Test func theNextDaysAreKnownInAdvance() throws {
        let todos = store()
        add("Heute", to: todos)
        add("Morgen", "2026-12-30", "09:00", to: todos)
        add("Neujahr", "2027-01-01", to: todos)
        let schedule = Routine.Schedule(rule: RepeatRule(unit: .day, count: 4), basis: .fixed, start: day("2026-12-31"))
        todos.adopt(Routine(id: UUID(), name: "Handtuch wechseln", schedule: schedule, createdAt: clock.now, changedAt: clock.now))
        let early = todos.glance
        #expect(early.open(on: "2026-12-29").map(\.title) == ["Heute"])
        for id in ["2026-12-30", "2026-12-31", "2027-01-01", "2027-01-06"] {
            clock.now = day(id).date(at: ClockTime(hour: 8, minute: 0))
            todos.refresh()
            let list = todos.day(todos.today)
            #expect(early.open(on: id).map(\.title) == list.open.map(\.title), "\(id)")
        }
    }

    @Test func doneAndDeletedDisappear() throws {
        let todos = store()
        add("Erledigt", to: todos)
        let id = add("Gelöscht", to: todos)
        todos.remove(id)
        #expect(todos.glance.items.map(\.title) == ["Erledigt"] && todos.glance.doneOn == nil)
        todos.setDone(try #require(todos.day(todos.today).open.first), true)
        #expect(todos.glance.items.isEmpty && todos.glance.doneOn == "2026-12-29")
    }

    @Test func onlyChangesReachTheWidget() {
        var written: [TodoGlance] = [], reloads = 0, works = false
        let glancer = TodoGlancer(write: { if works { written.append($0) }; return works }, reload: { reloads += 1 })
        let todos = store()
        add("Eins", to: todos)
        glancer.update(todos.glance)
        #expect(reloads == 0, "Nothing new to draw")
        works = true
        glancer.update(todos.glance)
        glancer.update(todos.glance)
        #expect(written.count == 1 && reloads == 1, "Tried again after a failure, then only once")
        add("Zwei", to: todos)
        glancer.update(todos.glance)
        #expect(written.last?.items.count == 2 && reloads == 2)
    }

    /// The order of the brief, through ticking off, taking back and another time.
    @Test func theAcceptanceList() throws {
        let todos = store()
        add("Handtuch wechseln", to: todos)
        let laundry = add("Wäsche", "2026-12-29", "15:30", to: todos)
        add("Friseur", "2026-12-29", "09:00", to: todos)
        add("Staubsaugen", "2026-12-29", "12:00", to: todos)
        func check(_ expected: [String]) {
            #expect(todos.day(todos.today).open.map(\.title) == expected)
            #expect(todos.glance.open(on: "2026-12-29").map(\.title) == expected)
        }
        check(["Friseur", "Staubsaugen", "Wäsche", "Handtuch wechseln"])
        todos.setDone(try #require(todos.day(todos.today).open.first), true)
        check(["Staubsaugen", "Wäsche", "Handtuch wechseln"])
        todos.setDone(try #require(todos.day(todos.today).done.first), false)
        check(["Friseur", "Staubsaugen", "Wäsche", "Handtuch wechseln"])
        var draft = TodoDraft(try #require(todos.book.todos[laundry]))
        draft.time = ClockTime(hour: 11, minute: 0)
        #expect(todos.save(draft))
        check(["Friseur", "Wäsche", "Staubsaugen", "Handtuch wechseln"])
        draft = TodoDraft(try #require(todos.book.todos[laundry]))
        draft.time = nil
        #expect(todos.save(draft))
        check(["Friseur", "Staubsaugen", "Handtuch wechseln", "Wäsche"])
    }

    /// Four, then ticked off one after the other.
    @Test func theRestIsCounted() throws {
        let todos = store()
        for (title, time) in [("Fertig machen", "15:50"), ("Friseur", "16:30"), ("Wäsche", "17:00"), ("Handtuch wechseln", nil)] { add(title, "2026-12-29", time, to: todos) }
        for (open, shown, narrow) in [(4, 2, 1), (3, 3, 1), (2, 2, 2), (1, 1, 1)] {
            let list = todos.glance.open(on: "2026-12-29")
            #expect(list.count == open && TodoGlance.shown(of: open, lines: 3) == shown && TodoGlance.shown(of: open, lines: 2) == narrow)
            todos.setDone(try #require(todos.day(todos.today).open.first), true)
        }
        #expect(todos.glance.items.isEmpty && todos.glance.doneOn == "2026-12-29")
        #expect(TodoGlance.shown(of: 5, lines: 3) == 2)
    }

    @Test func leavingTheAccountIsNoticed() async throws {
        let backend = MemoryBackend(server: MemoryServer(), isSignedIn: true)
        let sync = SyncStore(backend: backend, folder: nil, deviceID: "test", name: "iPhone", kind: .iPhone, lanes: { _ in [] })
        var events: [String] = []
        sync.onOpen = { _ in events.append("open") }
        sync.onClose = { events.append("close") }
        #expect(await sync.restore())
        await sync.signOut()
        #expect(events == ["open", "close"])
        #expect(await !sync.restore())
        #expect(events == ["open", "close", "close"], "Also known after the next launch")
    }

    /// Through the real keychain, with a group like the one a signing tool gives.
    @Test func theNoteArrives() {
        let glance = TodoGlance(items: [.init(title: "Wäsche aufhängen", day: "2026-12-29", time: "13:00")], doneOn: "2026-12-28")
        #expect(TodoGlanceNote.write(glance))
        #expect(TodoGlanceNote.read() == .glance(glance))
        #expect(TodoGlanceNote.write(TodoGlance()) && TodoGlanceNote.read() == .glance(TodoGlance()))
    }
}

/// The widget in the sizes of small and large iPhones.
final class TodoWidgetFrames: XCTestCase {
    @MainActor
    func testFrames() throws {
        let today = "2026-12-29"
        func items(_ list: [(String, String?)], _ day: String = "2026-12-29") -> [TodoGlance.Item] { list.map { .init(title: $0.0, day: day, time: $0.1) } }
        let all = items([("Fertig machen", "15:50"), ("Friseur", "16:30"), ("Wäsche", "17:00"), ("Handtuch wechseln", nil), ("Geschirrspüler ausräumen", nil)])
        let long = items([("Rechnung für die neue Waschmaschine heraussuchen und verschicken", "09:00")]), untimed = items([("Vorbereitung der Abschlusspräsentation für die ganze Gruppe", nil)])
        let old = items([("Anrufen", "18:00")], "2026-12-28"), older = items([("Bücher zurückgeben", nil)], "2026-12-26")
        let lists = (1...5).map { Array(all.prefix($0)) } + [
            items([("Wäsche aufhängen", nil)]), long, untimed, old, long + all.prefix(1), long + all.prefix(2),
            items([("Wäsche aufhängen", "13:00"), ("Friseur anrufen", "14:00")]), untimed + older, old + all.prefix(1) + older,
        ]
        let states: [TodoGlanceNote.Reading] = lists.map { .glance(TodoGlance(items: $0)) } + [
            .glance(TodoGlance(doneOn: today)), .glance(TodoGlance()), .glance(TodoGlance(isSignedOut: true)), .missing,
        ]
        for (name, size, type) in [("small", CGSize(width: 157, height: 67), DynamicTypeSize.large), ("usual", CGSize(width: 160, height: 72), .large), ("large", CGSize(width: 172, height: 76), .large), ("type", CGSize(width: 160, height: 72), .xxLarge), ("huge", CGSize(width: 160, height: 72), .accessibility3)] {
            let sheet = LazyVGrid(columns: [GridItem(.fixed(190)), GridItem(.fixed(190)), GridItem(.fixed(190))], spacing: 12) {
                ForEach(states.indices, id: \.self) { index in
                    TodoGlanceView(reading: states[index], day: today, yesterday: "2026-12-28")
                        .frame(width: size.width, height: size.height)
                        .border(.white.opacity(0.15))
                }
            }
            .padding(16)
            .background(Color(white: 0.1))
            .environment(\.colorScheme, .dark)
            .dynamicTypeSize(type)
            let renderer = ImageRenderer(content: sheet.frame(width: 640))
            renderer.scale = 2
            let attachment = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
            attachment.name = "todos-iphone-widget-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

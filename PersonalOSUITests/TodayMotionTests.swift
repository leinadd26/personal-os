import XCTest

/// Plays every interaction while motion.yml records the simulator, so that transitions can be
/// reviewed frame by frame. Each step's time is attached to find it in the recording.
final class TodayMotionTests: XCTestCase {
    @MainActor private var steps: [String] = []

    // MARK: Tours

    @MainActor
    func testDropAndReorder() {
        var app = launch("empty")
        step("drop-first-block") { drop(app, "productive", on: elements(app, "slot").element(boundBy: 0)) }
        step("drop-second-block") { drop(app, "sport", on: blocks(app).firstMatch, dy: 1.1) }
        step("drop-anchor") { drop(app, "anchor", on: elements(app, "slot").element(boundBy: 0)) }
        step("drop-cancelled") { drop(app, "productive", on: app.buttons["plan-mode"]) }
        step("drop-below-end") { drop(app, "productive", on: elements(app, "anchor").element(boundBy: elements(app, "anchor").count - 1), dy: 2.5) }

        app = launch("filled")
        step("reorder-across-anchor") { reorder(blocks(app).element(boundBy: 0), dy: 210) }
        app = launch("filled")
        step("reorder-pause-resists") { reorder(blocks(app).element(boundBy: 0), dy: 62) }
        step("reorder-swap-neighbours") { reorder(blocks(app).element(boundBy: 0), dy: 140) }
        step("reorder-upwards") { reorder(blocks(app).element(boundBy: 2), dy: -330) }
        step("reorder-anchor") { reorder(elements(app, "anchor").element(boundBy: 1), dy: -150) }
    }

    @MainActor
    func testSwipesAndUndo() {
        let app = launch("filled")
        step("delete-by-button") {
            swipe(blocks(app).firstMatch, from: 0.7, to: 0.45)
            tap(app.buttons["Löschen"].firstMatch)
        }
        step("undo") { tap(app.buttons["undo"].firstMatch) }
        step("duplicate-by-button") {
            swipe(blocks(app).firstMatch, from: 0.4, to: 0.65)
            tap(app.buttons["Duplizieren"].firstMatch)
        }
        step("delete-by-full-swipe") { swipe(blocks(app).firstMatch, from: 0.9, to: 0.05, .fast) }
        step("undo-expires", settle: 6) {}
        step("duplicate-by-full-swipe") { swipe(blocks(app).firstMatch, from: 0.1, to: 0.98, .fast) }
        step("delete-anchor") {
            swipe(elements(app, "anchor").element(boundBy: 1), from: 0.7, to: 0.45)
            tap(app.buttons["Löschen"].firstMatch)
        }
        step("undo-anchor") { tap(app.buttons["undo"].firstMatch) }
        step("swipe-other-row-while-open") {
            swipe(blocks(app).element(boundBy: 0), from: 0.7, to: 0.45)
            swipe(blocks(app).element(boundBy: 1), from: 0.4, to: 0.65)
        }
        step("tap-closes-swipe") { tap(app.staticTexts["Dein Tag"].firstMatch) }
        step("scroll-down") { app.swipeUp(velocity: .slow) }
        step("scroll-up") { app.swipeDown(velocity: .slow) }
    }

    @MainActor
    func testModeChanges() {
        let mode = { (app: XCUIApplication) in app.buttons["plan-mode"] }
        var app = launch("filled")
        step("finish") { tap(mode(app)) }
        step("edit") { tap(mode(app)) }
        step("toggle-quickly") { mode(app).tap(); mode(app).tap() }
        step("finish-with-open-swipe") {
            swipe(blocks(app).firstMatch, from: 0.7, to: 0.45)
            tap(mode(app))
        }
        step("overview-swipe-does-nothing") { swipe(blocks(app).firstMatch, from: 0.7, to: 0.45) }
        step("edit-again") { tap(mode(app)) }
        step("finish-with-undo") {
            swipe(blocks(app).firstMatch, from: 0.9, to: 0.05, .fast)
            tap(mode(app))
        }
        app = launch("empty")
        step("finish-empty") { tap(mode(app)) }
        step("edit-empty") { tap(mode(app)) }
        app = launch("filled", appearance: "dark")
        step("finish-dark") { tap(mode(app)) }
        step("edit-dark") { tap(mode(app)) }
        step("reorder-dark") { reorder(blocks(app).element(boundBy: 0), dy: 210) }
        step("drop-dark") { drop(app, "sport", on: blocks(app).firstMatch, dy: 1.1) }
    }

    @MainActor
    func testMenusAndRenaming() {
        let app = launch("filled")
        step("duration-menu") { tap(app.buttons["Dauer"].firstMatch) }
        step("duration-choose") { choose(app, "25 Minuten") }
        step("activity-menu") { tap(app.buttons["Aktivität"].firstMatch) }
        step("activity-remove") { choose(app, "Auswahl entfernen") }
        step("workspace-menu") { tap(app.buttons["Workspace"].firstMatch) }
        step("workspace-choose") { choose(app, "Studium") }
        step("pause-menu") { tap(app.buttons["pause"].firstMatch) }
        step("pause-choose") { choose(app, "10 Minuten") }
        step("rename-start") { tap(app.buttons["Mittagessen"].firstMatch) }
        step("rename-type") { app.typeText(" mit Freunden") }
        step("rename-done") { app.typeText("\n") }
        step("rename-then-finish") {
            tap(app.buttons["Frühstück"].firstMatch)
            app.typeText(" spät")
            tap(app.buttons["plan-mode"])
        }
    }

    // MARK: Steps

    @MainActor
    private func step(_ name: String, settle: TimeInterval = 1.6, _ action: () -> Void) {
        let start = Date.now.timeIntervalSince1970
        action()
        Thread.sleep(forTimeInterval: settle)
        steps.append("\(name) \(start) \(Date.now.timeIntervalSince1970)")
    }

    override func tearDown() async throws {
        await MainActor.run {
            let attachment = XCTAttachment(string: steps.joined(separator: "\n"))
            attachment.name = "steps"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    // MARK: Gestures

    @MainActor
    private func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 3) else { return XCTFail("Missing: \(element)") }
        element.tap()
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ label: String) {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", label)
        tap(app.buttons.matching(predicate).firstMatch)
    }

    @MainActor
    private func drop(_ app: XCUIApplication, _ tool: String, on target: XCUIElement, dy: CGFloat = 0.5) {
        let source = elements(app, "palette-\(tool)").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy))
        source.press(forDuration: 0.8, thenDragTo: end, withVelocity: 500, thenHoldForDuration: 0.8)
    }

    @MainActor
    private func reorder(_ element: XCUIElement, dy: CGFloat) {
        // On the empty middle of the title row, away from the menus.
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3))
        start.press(forDuration: 0.9, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 200, thenHoldForDuration: 0.8)
    }

    @MainActor
    private func swipe(_ element: XCUIElement, from start: CGFloat, to end: CGFloat, _ velocity: XCUIGestureVelocity = .slow) {
        let origin = element.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.25))
        let target = element.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.25))
        origin.press(forDuration: 0.02, thenDragTo: target, withVelocity: velocity, thenHoldForDuration: 0.1)
    }
}

import XCTest

/// Plays every interaction while motion.yml records the simulator, so that transitions can be
/// reviewed frame by frame. Each step's time is attached to find it in the recording.
final class TodayMotionTests: XCTestCase {
    // MARK: Tours

    @MainActor
    func testDropAndReorder() {
        var app = launch("empty")
        step("drop-below-end") { drop(app, "sport", on: elements(app, "slot").element(boundBy: 2), dy: 2.5) }
        app = launch("empty")
        step("drop-first-block") { drop(app, "productive", on: elements(app, "slot").element(boundBy: 0)) }
        step("drop-second-block") { drop(app, "sport", on: blocks(app).firstMatch, dy: 1.1) }
        step("drop-anchor") { drop(app, "anchor", on: elements(app, "slot").element(boundBy: 0)) }
        step("drop-cancelled") { drop(app, "productive", on: app.buttons["plan-mode"]) }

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
        step("undo-expires", settle: 13) {}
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
        step("tap-closes-swipe") { tap(app.staticTexts["page-title"].firstMatch) }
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

    /// The buttons at the top right, in both directions, slowed down, interrupted and after a menu.
    @MainActor
    func testHeader() {
        let slow = ["-animationSpeed", "0.2"]
        let mode = { (app: XCUIApplication) in app.buttons["plan-mode"] }
        var app = launch("filled", appearance: "dark")
        step("ten-changes") { for _ in 1...10 { tap(mode(app)) } }
        step("two-quick-taps") { mode(app).tap(withNumberOfTaps: 2, numberOfTouches: 1) }
        step("three-quick-taps") { mode(app).tap(withNumberOfTaps: 3, numberOfTouches: 1) }
        step("four-quick-taps") { mode(app).tap(withNumberOfTaps: 4, numberOfTouches: 1) }
        step("five-quick-taps") { mode(app).tap(withNumberOfTaps: 5, numberOfTouches: 1) }

        app = launch("filled", appearance: "dark", extra: slow)
        step("finish-slowly", settle: 5) { tap(mode(app)) }
        step("edit-slowly", settle: 5) { tap(mode(app)) }
        step("reversed-slowly", settle: 5) { for _ in 1...5 { mode(app).tap() } }
        app = launch("filled", extra: slow)
        step("finish-slowly-light", settle: 5) { tap(mode(app)) }
        step("edit-slowly-light", settle: 5) { tap(mode(app)) }
        tap(app.buttons["Bibliothek"].firstMatch)
        tap(app.buttons["section-templates"])
        step("edit-template-slowly", settle: 5) { tap(app.buttons["template-mode"]) }
        step("save-template-slowly", settle: 5) { tap(app.buttons["template-mode"]) }
        step("template-reversed-slowly", settle: 5) { for _ in 1...4 { app.buttons["template-mode"].tap() } }

        app = launch("month", appearance: "dark", extra: ["-now", "2026-12-16T10:00:00"])
        tap(app.buttons["destination-tomorrow"])
        step("finish-tomorrow") { tap(mode(app)) }
        step("edit-tomorrow") { tap(mode(app)) }
        tap(app.buttons["destination-calendar"])
        tap(app.buttons["day-2026-12-24"])
        step("finish-long-day") { tap(mode(app)) }
        step("edit-long-day") { tap(mode(app)) }
    }

    /// The menu beside the main button opens and closes like the system's own in the library.
    @MainActor
    func testHeaderMenu() {
        func openAndClose(_ app: XCUIApplication, _ menu: String) {
            tap(app.buttons[menu])
            Thread.sleep(forTimeInterval: 1)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.97)).tap()
        }
        for look in ["dark", "light"] {
            let app = launch("filled", appearance: look)
            step("templates-\(look)") { openAndClose(app, "templates") }
            step("finish-after-menu-\(look)") { tap(app.buttons["plan-mode"]) }
            step("more-\(look)") { openAndClose(app, "more") }
            step("edit-after-menu-\(look)") { tap(app.buttons["plan-mode"]) }
            tap(app.buttons["Bibliothek"].firstMatch)
            tap(app.buttons["section-templates"])
            step("system-menu-\(look)") { openAndClose(app, "more") }
        }
    }

    @MainActor
    func testMenusAndRenaming() {
        var app = launch("filled")
        step("duration-menu") { tap(app.buttons["Dauer"].firstMatch) }
        step("duration-choose") { choose(app, "25 Minuten") }
        step("activity-menu") { tap(app.buttons["Aktivität"].firstMatch) }
        step("activity-remove") { choose(app, "Auswahl entfernen") }
        step("workspace-menu") { tap(app.buttons["Workspace"].firstMatch) }
        step("workspace-choose") { choose(app, "Studium") }
        step("pause-menu") { tap(app.buttons["pause"].firstMatch) }
        step("pause-choose") { choose(app, "10 Minuten") }
        step("rename-start") { tapName(app, "Mittagessen") }
        step("rename-type") { app.typeText(" mit Freunden") }
        step("rename-done") { app.typeText("\n") }
        // A new start, because the keyboard may have scrolled the first row away.
        app = launch("filled")
        step("rename-then-finish") {
            tapName(app, "Frühstück")
            app.typeText(" spät")
            tap(app.buttons["plan-mode"])
        }
    }

    @MainActor
    func testPlanner() {
        let app = launch("month", extra: ["-now", "2026-12-16T10:00:00"])
        step("open-tomorrow") { tap(app.buttons["destination-tomorrow"]) }
        step("open-calendar") { tap(app.buttons["destination-calendar"]) }
        step("next-month") { tap(app.buttons["month-next"]) }
        step("previous-month") { tap(app.buttons["month-previous"]) }
        step("open-full-day") { tap(app.buttons["day-2026-12-24"]) }
        step("symbol-open") { tap(app.buttons["anchor-symbol"].firstMatch) }
        step("symbol-choose") { tap(app.buttons["symbol-house"]) }
        step("template-menu") { tap(app.buttons["templates"]) }
        step("template-question") { tap(app.buttons["Lerntag"].firstMatch) }
        step("template-replace") { tap(app.buttons["Plan ersetzen"].firstMatch) }
        step("finish-future-day") { tap(app.buttons["plan-mode"]) }
        step("back-to-calendar") { tap(app.buttons["back-to-calendar"]) }
        step("open-today") { tap(app.buttons["destination-today"]) }
    }

    @MainActor
    func testLibrary() {
        let app = launch("filled")
        step("open-library") { tap(app.buttons["Bibliothek"].firstMatch) }
        step("archive-activity") { swipe(app.buttons["activity-Lesen"], from: 0.9, to: 0.05, .fast) }
        step("open-workspaces") { tap(app.buttons["section-workspaces"]) }
        step("other-workspace") { tap(app.buttons["entry-Studium"]) }
        step("open-templates") { tap(app.buttons["section-templates"]) }
        step("other-template") { tap(app.buttons["entry-Projekttag"]) }
        step("edit-template") { tap(app.buttons["template-mode"]) }
        step("save-template") { tap(app.buttons["template-mode"]) }
        step("edit-template-again") { tap(app.buttons["template-mode"]) }
        step("leave-editor") { tap(app.buttons["back-to-templates"]) }
        step("open-planner") { tap(app.buttons["Planer"].firstMatch) }
    }

    @MainActor
    func testDropsBetweenRows() {
        step("drops-between-rows") { XCTAssertEqual(lostDrops(), [], "Lost at these offsets") }
    }

    // MARK: Steps

    @MainActor
    private func step(_ name: String, settle: TimeInterval = 1.6, _ action: () -> Void) {
        let start = Date.now.timeIntervalSince1970
        action()
        Thread.sleep(forTimeInterval: settle)
        let attachment = XCTAttachment(string: "\(name) \(start) \(Date.now.timeIntervalSince1970)\n")
        attachment.name = "step"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Gestures

    @MainActor
    private func choose(_ app: XCUIApplication, _ label: String) {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", label)
        tap(app.buttons.matching(predicate).firstMatch)
    }

    @MainActor
    private func drop(_ app: XCUIApplication, _ tool: String, on target: XCUIElement, dy: CGFloat = 0.5) {
        let source = elements(app, "palette-\(tool)").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy))
        // Long holds: right after a start, slow simulators need a moment to turn the lift into a drag.
        source.press(forDuration: 1.5, thenDragTo: end, withVelocity: 400, thenHoldForDuration: 1.5)
    }

    @MainActor
    private func swipe(_ element: XCUIElement, from start: CGFloat, to end: CGFloat, _ velocity: XCUIGestureVelocity = .slow) {
        let origin = element.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.25))
        let target = element.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.25))
        origin.press(forDuration: 0.02, thenDragTo: target, withVelocity: velocity, thenHoldForDuration: 0.1)
    }
}

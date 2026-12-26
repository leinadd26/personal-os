import XCTest

/// Produces the screenshots and checks the native gestures on a real simulator.
final class TodayUITests: XCTestCase {
    // MARK: Screenshots

    @MainActor func testScreenshotsLight() { captureAll("light") }
    @MainActor func testScreenshotsDark() { captureAll("dark") }

    @MainActor
    private func captureAll(_ appearance: String) {
        for (orientation, name) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            for scenario in ["empty", "filled", "overview"] {
                let app = launch(scenario, orientation: orientation, appearance: appearance)
                capture(app, "\(scenario)-\(name)-\(appearance)")
            }
        }
    }

    // MARK: Interactions

    @MainActor
    func testDragFromPaletteInsertsBlockWithoutModal() {
        let app = launch("empty")
        XCTAssertEqual(blocks(app).count, 0)
        let tool = app.descendants(matching: .any)["palette-productive"].firstMatch
        let slot = app.descendants(matching: .any).matching(identifier: "slot").firstMatch
        tool.press(forDuration: 0.8, thenDragTo: slot, withVelocity: .slow, thenHoldForDuration: 0.8)
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        capture(app, "interaction-after-drop")
    }

    @MainActor
    func testSwipeRevealsDeleteAndUndoRestores() {
        let app = launch("filled")
        let before = blocks(app).count
        shortSwipe(blocks(app).firstMatch, from: 0.7, to: 0.45)
        let delete = app.buttons["Löschen"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        capture(app, "interaction-swipe-delete")
        delete.tap()

        let undo = app.buttons["undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        capture(app, "interaction-undo")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 3))
        XCTAssertEqual(blocks(app).count, before)
    }

    @MainActor
    func testSwipeRevealsDuplicate() {
        let app = launch("filled")
        shortSwipe(blocks(app).firstMatch, from: 0.4, to: 0.65)
        let duplicate = app.buttons["Duplizieren"].firstMatch
        XCTAssertTrue(duplicate.waitForExistence(timeout: 3))
        capture(app, "interaction-swipe-duplicate")
        let palette = app.descendants(matching: .any)["palette-productive"].firstMatch
        XCTAssertLessThan(blocks(app).firstMatch.frame.maxX, palette.frame.minX)
        duplicate.tap()
        capture(app, "interaction-after-duplicate")
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testFullSwipeDeletesDirectly() {
        // Portrait shows the whole plan; off-screen rows would not be counted.
        let app = launch("filled", orientation: .portrait)
        let all = blocks(app)
        let before = all.count
        let block = all.firstMatch
        let start = block.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.25))
        let end = block.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.25))
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["undo"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(all.count, before - 1)
    }

    /// The timeline does not clip its content, so blocks must vanish behind the header.
    @MainActor
    func testScrolledBlocksStayBehindHeader() {
        let app = launch("filled")
        let block = blocks(app).element(boundBy: 1)
        let start = block.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 0, dy: -110))
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        capture(app, "interaction-scrolled")
        XCTAssertTrue(app.buttons["plan-mode"].isHittable)
    }

    @MainActor
    func testFinishAndEditToggleTheSamePage() {
        let app = launch("filled")
        let palette = app.descendants(matching: .any)["palette-anchor"].firstMatch
        XCTAssertTrue(palette.exists)
        app.buttons["plan-mode"].tap()
        XCTAssertTrue(palette.waitForNonExistence(timeout: 3))
        capture(app, "interaction-after-finish")
        app.buttons["plan-mode"].tap()
        XCTAssertTrue(palette.waitForExistence(timeout: 3))
        capture(app, "interaction-after-edit")
    }

    /// However quickly the mode changes: one main action, one matching menu, and both do what they say.
    @MainActor
    func testEveryModeHasExactlyOneMatchingMenu() {
        func check(_ app: XCUIApplication, isPlanning: Bool, _ moment: String) {
            let shown = app.buttons[isPlanning ? "templates" : "more"]
            XCTAssertTrue(shown.waitForExistence(timeout: 3), moment)
            XCTAssertEqual(app.buttons.matching(identifier: "templates").count, isPlanning ? 1 : 0, moment)
            XCTAssertEqual(app.buttons.matching(identifier: "more").count, isPlanning ? 0 : 1, moment)
            XCTAssertEqual(app.buttons["plan-mode"].label, isPlanning ? "Finish planning" : "Edit plan", moment)
        }
        func checkMenu(_ app: XCUIApplication, isPlanning: Bool) {
            tap(app.buttons[isPlanning ? "templates" : "more"])
            XCTAssertTrue(app.buttons["Als Vorlage speichern"].waitForExistence(timeout: 3))
            XCTAssertEqual(app.buttons["Lerntag"].exists, isPlanning)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.97)).tap()
            XCTAssertTrue(app.buttons["Als Vorlage speichern"].waitForNonExistence(timeout: 3))
        }

        let app = launch("filled")
        let mode = app.buttons["plan-mode"]
        var isPlanning = true
        let rightEdge = mode.frame.maxX
        for round in 1...10 {
            mode.tap()
            isPlanning.toggle()
            // Right away, without waiting for the buttons to come to rest.
            if round <= 4 { checkMenu(app, isPlanning: isPlanning) }
            check(app, isPlanning: isPlanning, "Change \(round)")
        }
        for taps in [2, 3, 5, 4, 3] {
            mode.tap(withNumberOfTaps: taps, numberOfTouches: 1)
            if !taps.isMultiple(of: 2) { isPlanning.toggle() }
            Thread.sleep(forTimeInterval: 1)
            check(app, isPlanning: isPlanning, "\(taps) quick taps")
            checkMenu(app, isPlanning: isPlanning)
            let menu = app.buttons[isPlanning ? "templates" : "more"].frame
            XCTAssertEqual(mode.frame.maxX, rightEdge, accuracy: 1)
            XCTAssertEqual(mode.frame.minX - menu.maxX, 12, accuracy: 1)
        }
    }

    // MARK: Helpers

    @MainActor
    private func shortSwipe(_ element: XCUIElement, from start: CGFloat, to end: CGFloat) {
        let origin = element.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.25))
        let target = element.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.25))
        origin.press(forDuration: 0.02, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    @MainActor
    func testReorderingChangesTheOrder() throws {
        // Starts as anchor, 90, 45, anchor, sport, 60.
        let moves: [(String, String, Int, CGFloat, [String])] = [
            ("across an anchor", "block", 0, 210, ["A", "45", "A", "90", "S", "60"]),
            ("upwards", "block", 2, -330, ["A", "S", "90", "45", "A", "60"]),
            ("swap neighbours", "block", 0, 140, ["A", "45", "90", "A", "S", "60"]),
            ("only over the pause", "block", 0, 62, ["A", "90", "45", "A", "S", "60"]),
            ("anchor", "anchor", 1, -150, ["A", "90", "A", "45", "S", "60"]),
        ]
        for (name, identifier, index, dy, expected) in moves {
            let app = launch("filled")
            XCTAssertEqual(Array(try order(app).prefix(6)), ["A", "90", "45", "A", "S", "60"])
            reorder(elements(app, identifier).element(boundBy: index), dy: dy)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(Array(try order(app).prefix(6)), expected, name)
        }
    }

    @MainActor
    func testNoDropIsLost() {
        XCTAssertEqual(lostDrops(), [], "Lost at these offsets")
    }

    @MainActor
    func testKeyboardLeavesThePageInPlace() {
        let app = launch("filled")
        let button = app.buttons["plan-mode"]
        let tile = elements(app, "palette-productive").firstMatch
        let before = (button.frame.minY, tile.frame.minY)
        elements(app, "anchor").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(button.frame.minY, before.0, accuracy: 1)
        XCTAssertEqual(tile.frame.minY, before.1, accuracy: 1)
    }
}

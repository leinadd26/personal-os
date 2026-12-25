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

    // MARK: Helpers

    @MainActor
    private func launch(_ scenario: String, orientation: UIDeviceOrientation = .landscapeLeft, appearance: String = "light") -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", scenario, "-appearance", appearance]
        app.launch()
        XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    private func blocks(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "block")
    }

    @MainActor
    private func shortSwipe(_ element: XCUIElement, from start: CGFloat, to end: CGFloat) {
        let origin = element.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.25))
        let target = element.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.25))
        origin.press(forDuration: 0.02, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        // The full screen, because app screenshots are cropped in landscape on iPad.
        // collect_screenshots.py turns landscape images upright.
        // Let springs and glass settle.
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

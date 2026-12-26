import XCTest

extension XCTestCase {
    @MainActor
    func launch(_ scenario: String, orientation: UIDeviceOrientation = .landscapeLeft, appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", scenario, "-appearance", appearance, "-undoSeconds", "12"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    func capture(_ app: XCUIApplication, _ name: String) {
        // The full screen, because app screenshots are cropped in landscape on iPad.
        // collect_screenshots.py turns landscape images upright.
        // Let springs and glass settle.
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        guard element.waitForExistence(timeout: 5) else {
            return XCTFail("Missing: \(element)", file: file, line: line)
        }
        element.tap()
    }

    /// The system reports the whole row as the button, but only the name itself reacts.
    @MainActor
    func tapName(_ app: XCUIApplication, _ name: String) {
        app.buttons[name].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
    }

    @MainActor
    func blocks(_ app: XCUIApplication) -> XCUIElementQuery {
        elements(app, "block")
    }

    @MainActor
    func elements(_ app: XCUIApplication, _ identifier: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: identifier)
    }

    @MainActor
    func reorder(_ element: XCUIElement, dy: CGFloat) {
        // On the empty middle of the title row, away from the menus.
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3))
        start.press(forDuration: 0.9, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 200, thenHoldForDuration: 1.5)
    }

    /// Drops a tool at several places on and between two rows; every one of them has to arrive.
    /// Returns the offsets at which nothing was inserted.
    @MainActor
    func lostDrops() -> [Double] {
        [0.9, 1.0, 1.05, 1.1, 1.15, 1.25, 1.4, 1.6].filter { dy in
            let app = launch("filled", orientation: .portrait)
            let before = blocks(app).count
            let tool = elements(app, "palette-sport").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            // The second block is followed by an anchor.
            let target = blocks(app).element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy))
            tool.press(forDuration: 1.5, thenDragTo: target, withVelocity: 400, thenHoldForDuration: 1.5)
            Thread.sleep(forTimeInterval: 1.5)
            return blocks(app).count != before + 1
        }
    }

    /// The visible order from top to bottom: "A" for anchors, minutes for productive blocks, "S" for sport.
    /// Read from one snapshot: separate queries can mix up rows that have just moved.
    @MainActor
    func order(_ app: XCUIApplication) throws -> [String] {
        func all(_ element: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
            [element] + element.children.flatMap { all($0) }
        }
        return all(try app.snapshot())
            .filter { $0.identifier == "block" || $0.identifier == "anchor" }
            .sorted { $0.frame.minY < $1.frame.minY }
            .map { item in
                if item.identifier == "anchor" { return "A" }
                let duration = all(item).first { $0.label == "Dauer" }?.value as? String
                return duration?.replacingOccurrences(of: " Minuten", with: "") ?? "S"
            }
    }
}

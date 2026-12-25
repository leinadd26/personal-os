import XCTest

extension XCTestCase {
    @MainActor
    func launch(_ scenario: String, orientation: UIDeviceOrientation = .landscapeLeft, appearance: String = "light") -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", scenario, "-appearance", appearance, "-undoSeconds", "12"]
        app.launch()
        XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 20))
        return app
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

    /// The visible order from top to bottom: "A" for anchors, minutes for productive blocks, "S" for sport.
    @MainActor
    func order(_ app: XCUIApplication) -> [String] {
        let items = blocks(app).allElementsBoundByIndex + elements(app, "anchor").allElementsBoundByIndex
        return items.sorted { $0.frame.minY < $1.frame.minY }.map { item in
            if item.identifier == "anchor" { return "A" }
            let duration = item.buttons["Dauer"].firstMatch
            guard duration.exists, let value = duration.value as? String else { return "S" }
            return value.replacingOccurrences(of: " Minuten", with: "")
        }
    }
}

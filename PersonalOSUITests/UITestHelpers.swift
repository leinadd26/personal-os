import XCTest

extension XCTestCase {
    @MainActor
    func launch(_ scenario: String, orientation: UIDeviceOrientation = .landscapeLeft, appearance: String = "light", variant: String = "") -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", scenario, "-appearance", appearance, "-undoSeconds", "12", "-variant", variant]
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
}

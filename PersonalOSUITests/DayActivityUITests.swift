import XCTest

/// The day outside the app: Dynamic Island and lock screen. The system draws both, so the steps are
/// taken where the user would take them.
final class DayActivityUITests: XCTestCase {
    private var system: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    @MainActor
    func testTheIslandCarriesOutTheDay() {
        let app = launchPhone("empty")
        tap(app.buttons["try-example"])
        advance(app, "Block starten", then: "Block beenden")
        leave(app, "focus")

        expand("focus", showing: "Block beenden")
        tapOutside("Block beenden")
        capture(app, "island-pause-expanded")
        tapOutside("Pause beenden")
        capture(app, "island-ready-expanded")
        // Ending the pause has started nothing.
        app.activate()
        XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 10))
        XCTAssertEqual(runAction(app), "Block starten")

        advance(app, "Block starten", then: "Block beenden")
        advance(app, "Block beenden", then: "Block starten")
        advance(app, "Block starten", then: "Zeit stoppen")
        leave(app, "sport")
        expand("sport", showing: "Zeit stoppen")
        tapOutside("Zeit stoppen")
        capture(app, "island-stopped-expanded")
        tapOutside("Fortsetzen")
        capture(app, "island-resumed-expanded")
        tapOutside("Zeit stoppen")
        capture(app, "island-stopped-again-expanded")
        tapOutside("Sport beenden")
        capture(app, "island-sport-ended-expanded")
        app.activate()
        XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 10))
        XCTAssertEqual(runAction(app), "Pause beenden")
    }

    // Every approved state in every place where the system shows it.

    @MainActor func testFocusStates() { look(at: ["01-focus-ready", "02-focus", "03-focus-over", "10-last-ready", "11-last"]) }
    @MainActor func testPauseStates() { look(at: ["04-pause", "05-pause-over", "09-pause-after-sport"]) }
    @MainActor func testSportStates() { look(at: ["06-sport-ready", "07-sport", "08-sport-stopped"]) }
    @MainActor func testLongStates() { look(at: ["21-long-focus", "22-long-over", "23-long-pause", "24-long-sport", "25-long-stopped"]) }

    /// The system draws again by itself, without the app.
    @MainActor
    func testTurningPoints() {
        for name in ["26-hour-turns", "27-plan-ends"] {
            let app = launchPhone("empty", extra: ["-activity", name])
            Thread.sleep(forTimeInterval: 1)
            XCUIDevice.shared.press(.home)
            for second in [16, 30, 50, 80] {
                Thread.sleep(forTimeInterval: second == 16 ? 15 : second == 80 ? 27 : 14)
                capture(app, "island-\(name)-compact-\(second)")
            }
            expand(name)
        }
    }

    @MainActor
    private func look(at names: [String]) {
        for name in names {
            let app = launchPhone("empty", extra: ["-activity", name])
            Thread.sleep(forTimeInterval: 1)
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2.5)
            capture(app, "island-\(name)-compact")
            expand(name)
            XCUIDevice.shared.press(.home)
            lock()
            let allow = system.buttons["Allow"].firstMatch
            if allow.exists {
                allow.tap()
                Thread.sleep(forTimeInterval: 1)
            }
            capture(app, "lock-\(name)")
        }
    }

    // MARK: Helpers

    @MainActor
    private func leave(_ app: XCUIApplication, _ name: String) {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        capture(app, "island-\(name)-compact")
    }

    /// Holding the island opens its large form.
    @MainActor
    private func expand(_ name: String) {
        system.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.2)
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "island-\(name)-expanded"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Right after the first start the system may take a while to draw the island.
    @MainActor
    private func expand(_ name: String, showing title: String) {
        for _ in 1...6 {
            expand(name)
            if system.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch.waitForExistence(timeout: 4) { return }
        }
    }

    @MainActor
    private func tapOutside(_ title: String, line: UInt = #line) {
        let button = system.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
        guard button.waitForExistence(timeout: 8) else {
            return XCTFail("\(title) is not offered: \(system.debugDescription.suffix(3000))", line: line)
        }
        button.tap()
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Locks and wakes the screen. There is no public way to do that in a test.
    @MainActor
    private func lock() {
        let button = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: button) else { return }
        XCUIDevice.shared.perform(button)
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.perform(button)
        Thread.sleep(forTimeInterval: 2)
    }
}

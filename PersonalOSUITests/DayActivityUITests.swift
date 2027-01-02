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
        tapOutside("Block beenden", then: "Pause beenden")
        capture(app, "island-pause-expanded")
        tapOutside("Pause beenden", then: "Zum Block")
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
        tapOutside("Zeit stoppen", then: "Sport beenden")
        capture(app, "island-stopped-expanded")
        tapOutside("Fortsetzen", then: "Zeit stoppen")
        capture(app, "island-resumed-expanded")
        tapOutside("Zeit stoppen", then: "Sport beenden")
        capture(app, "island-stopped-again-expanded")
        tapOutside("Sport beenden", then: "Pause beenden")
        capture(app, "island-sport-ended-expanded")
        app.activate()
        XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 10))
        XCTAssertEqual(runAction(app), "Pause beenden")
    }

    // Every approved state in every place where the system shows it.

    @MainActor func testFocusStates() { look(at: ["01-focus-ready", "02-focus", "03-focus-over", "10-last-ready", "11-last"]) }
    @MainActor func testPauseStates() { look(at: ["04-pause", "05-pause-over", "09-pause-after-sport", "33-short-pause"]) }
    @MainActor func testSportStates() { look(at: ["06-sport-ready", "07-sport", "08-sport-stopped"]) }
    @MainActor func testLongStates() { look(at: ["21-long-focus", "22-long-over", "23-long-pause", "24-long-sport", "25-long-stopped"]) }

    /// The time changes its format by itself, without the app.
    @MainActor
    func testTurningPoints() {
        for (name, times, pause) in [("26-hour-turns", 3, 10.0), ("28-six-minutes", 6, 4), ("29-last-minute", 24, 2.5)] {
            let app = launchPhone("empty", extra: ["-activity", name])
            Thread.sleep(forTimeInterval: 1)
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
            for shot in 0..<times {
                capture(app, "island-\(name)-compact-\(shot + 10)")
                Thread.sleep(forTimeInterval: pause)
            }
            expand(name)
        }
    }

    /// The remaining time goes on while the phone is locked and the app sleeps. Each picture has to show
    /// less than the one before: 68, 67, 66 minutes, and from 11 to 9 where a digit drops away.
    @MainActor
    func testTheRemainingTimeRunsOnWhileLocked() {
        for name in ["31-locked", "32-locked-pause"] {
            let app = launchPhone("empty", extra: ["-activity", name])
            Thread.sleep(forTimeInterval: 1)
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
            capture(app, "island-\(name)-compact-10")
            lock()
            allowActivities()
            for shot in 0..<5 {
                capture(app, "lock-\(name)-\(shot + 10)")
                Thread.sleep(forTimeInterval: 25)
            }
            // Dimmed, as it lies on the table.
            pressLockButton()
            Thread.sleep(forTimeInterval: 3)
            capture(app, "lock-\(name)-dimmed")
            pressLockButton()
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
            capture(app, "island-\(name)-compact-11")
        }
    }

    /// Drawn while the last minutes were still far.
    @MainActor
    func testTheLastMinutesComeByThemselves() {
        let app = launchPhone("empty", extra: ["-activity", "30-last-minutes"])
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.press(.home)
        for shot in 0..<14 {
            Thread.sleep(forTimeInterval: shot == 0 ? 3 : 12)
            capture(app, "island-30-last-minutes-compact-\(shot + 10)")
        }
        expand("30-last-minutes")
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
            allowActivities()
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
            if outside(title).waitForExistence(timeout: 4) { return }
        }
    }

    @MainActor
    private func tapOutside(_ title: String, then next: String, line: UInt = #line) {
        guard outside(title).waitForExistence(timeout: 8) else {
            return XCTFail("\(title) is not offered: \(system.debugDescription.suffix(3000))", line: line)
        }
        outside(title).tap()
        let start = Date.now
        // Looking for elements keeps a slow simulator from drawing the island, so it is left alone in between.
        var isShown = false
        while !isShown, Date.now.timeIntervalSince(start) < 90 {
            Thread.sleep(forTimeInterval: 6)
            isShown = outside(next).exists
        }
        print("TAP \(title) -> \(next): \(isShown) after \(Date.now.timeIntervalSince(start)) s")
        XCTAssertTrue(isShown, "\(next) after \(title)", line: line)
        Thread.sleep(forTimeInterval: 0.8)
    }

    @MainActor
    private func outside(_ title: String) -> XCUIElement {
        system.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The system asks once, and the question may still be on its way in.
    @MainActor
    private func allowActivities() {
        let allow = system.buttons["Allow"].firstMatch
        guard allow.waitForExistence(timeout: 3) else { return }
        Thread.sleep(forTimeInterval: 1)
        if allow.isHittable { allow.tap() }
        Thread.sleep(forTimeInterval: 1)
    }

    /// Locks and wakes the screen.
    @MainActor
    private func lock() {
        pressLockButton()
        Thread.sleep(forTimeInterval: 2)
        pressLockButton()
        Thread.sleep(forTimeInterval: 2)
    }

    /// There is no public way to do that in a test.
    @MainActor
    private func pressLockButton() {
        let button = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: button) else { return }
        XCUIDevice.shared.perform(button)
    }
}

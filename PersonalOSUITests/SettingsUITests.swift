import XCTest

private extension XCTestCase {
    @MainActor
    func title(_ app: XCUIApplication) -> String { elements(app, "sync-title").firstMatch.label }

    @MainActor
    func expectTitle(_ app: XCUIApplication, _ text: String, line: UInt = #line) {
        let element = elements(app, "sync-title").firstMatch
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 25), .completed, "Shows \(element.exists ? element.label : "nothing")", line: line)
    }

    /// The test account of the server in memory. Real credentials never appear in a test.
    @MainActor
    func signIn(_ app: XCUIApplication, password: String) {
        let email = app.textFields["sign-in-email"]
        tap(email)
        if (email.value as? String)?.contains("@") != true { email.typeText("test@example.com") }
        let field = app.secureTextFields["sign-in-password"]
        tap(field)
        field.typeText(password + "\n")
    }
}

/// The floating window on the iPad and what the iPhone reports back.
final class SettingsUITests: XCTestCase {
    @MainActor
    func testSigningInAndOut() {
        let app = launch("overview", appearance: "dark")
        XCTAssertEqual(app.buttons["settings"].value as? String, "Synchronisation offen")
        tap(app.buttons["settings"])
        expectTitle(app, "Gerät verbinden")
        capture(app, "settings-signed-out-dark")
        signIn(app, password: "falsch")
        XCTAssertTrue(elements(app, "sign-in-problem").firstMatch.waitForExistence(timeout: 5))
        signIn(app, password: "test")
        expectTitle(app, "Verbunden")
        XCTAssertTrue(elements(app, "device-iPhone").firstMatch.waitForExistence(timeout: 5))
        capture(app, "settings-connected-dark")
        tap(app.buttons["sync-now"])
        expectTitle(app, "Verbunden")
        tap(app.buttons["sign-out"])
        expectTitle(app, "Gerät verbinden")
        tap(app.buttons["settings-close"])
        XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testOfflineKeepsChanges() {
        for (look, orientation) in [("light", UIDeviceOrientation.landscapeLeft), ("dark", .portrait)] {
            let app = launch("overview", orientation: orientation, appearance: look, extra: ["-sync", "offline"])
            tap(app.buttons["settings"])
            expectTitle(app, "Offline")
            // The day and a template that only this test scenario has.
            XCTAssertTrue(elements(app, "sync-detail").firstMatch.label.hasPrefix("2 Änderungen lokal gespeichert"))
            capture(app, "settings-offline-\(look)")
        }
    }

    @MainActor
    func testProgressAppearsInThePlan() {
        for (look, orientation) in [("light", UIDeviceOrientation.landscapeLeft), ("dark", .portrait)] {
            let app = launch("progress", orientation: orientation, appearance: look, extra: ["-sync", "connected"])
            let labels = elements(app, "block-progress").allElementsBoundByIndex.map(\.label)
            XCTAssertEqual(labels.count, 3, "\(labels)")
            XCTAssertTrue(labels.last?.contains(/^Läuft seit \d\d:\d\d Uhr$/) == true, "\(labels)")
            XCTAssertTrue(labels.dropLast().allSatisfy { $0.contains(/^Beendet · (\d+ h )?\d+ min( \d+ s)?$/) }, "\(labels)")
            capture(app, "progress-\(look)")
        }
    }
}

/// The sheet on the iPhone.
final class PhoneSettingsUITests: XCTestCase {
    @MainActor
    func testSigningInFromTheEmptyDay() {
        let app = launchPhone("empty")
        tap(app.buttons["settings"])
        expectTitle(app, "Gerät verbinden")
        capture(app, "iphone-settings-signed-out")
        signIn(app, password: "test")
        expectTitle(app, "Verbunden")
        capture(app, "iphone-settings-connected")
        // Turning keeps the sheet open.
        turn(.landscapeLeft)
        expectTitle(app, "Verbunden")
        capture(app, "iphone-settings-landscape")
        turn(.portrait)
        tap(app.buttons["settings-close"])
        XCTAssertTrue(app.buttons["try-example"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testADayRunsOffline() {
        let app = launchPhone("overview", extra: ["-sync", "offline"])
        advance(app, "Block starten", then: "Block beenden")
        tap(app.buttons["settings"])
        expectTitle(app, "Offline")
        XCTAssertTrue(elements(app, "sync-detail").firstMatch.label.hasPrefix("1 Änderung lokal gespeichert"))
        capture(app, "iphone-settings-offline")
        tap(app.buttons["settings-close"])
        XCTAssertEqual(runAction(app), "Block beenden")
    }

    /// Trying the example out beside a real day, and back to exactly that day.
    @MainActor
    func testTheExampleLeavesTheRealDayAlone() {
        let app = launchPhone("overview")
        let name = elements(app, "run-name").firstMatch.label
        let position = elements(app, "run-position").firstMatch.label
        tap(app.buttons["settings"])
        capture(app, "iphone-settings-example")
        tap(app.buttons["start-example"])
        XCTAssertTrue(app.buttons["example-menu"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["settings-close"].exists)
        advance(app, "Block starten", then: "Block beenden")

        // Turning back in the middle of a block
        tap(app.buttons["example-menu"])
        tap(app.buttons["Beispieltag zurücksetzen"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(runAction(app), "Block starten")
        XCTAssertEqual(elements(app, "run-position").firstMatch.label, "Block 1 von 4")

        tap(app.buttons["example-menu"])
        tap(app.buttons["Zurück zu meinem Tag"].firstMatch)
        XCTAssertTrue(app.buttons["example-menu"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(elements(app, "run-name").firstMatch.label, name)
        XCTAssertEqual(elements(app, "run-position").firstMatch.label, position)

        // Not while the real day is under way
        advance(app, "Block starten", then: "Block beenden")
        tap(app.buttons["settings"])
        XCTAssertTrue(app.buttons["start-example"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["start-example"].isEnabled)
    }
}

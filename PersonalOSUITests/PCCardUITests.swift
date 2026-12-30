import XCTest

/// The card from the right edge of the iPhone. The PC is simulated in memory and answers like the real one.
final class PCCardUITests: XCTestCase {
    @MainActor
    private func swipeIn(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.998, dy: 0.45))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45)))
        XCTAssertTrue(card(app).waitForExistence(timeout: 5))
    }

    @MainActor
    private func card(_ app: XCUIApplication) -> XCUIElement { elements(app, "pc-card").firstMatch }

    @MainActor
    private func expect(_ app: XCUIApplication, _ identifier: String, _ text: String, timeout: TimeInterval = 10, line: UInt = #line) {
        let element = elements(app, identifier).firstMatch
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: timeout), .completed, "\(identifier) shows \(element.exists ? element.label : "nothing")", line: line)
    }

    @MainActor
    private func choose(_ app: XCUIApplication, _ name: String) {
        tap(app.buttons["pc-workspace"].firstMatch)
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).allElementsBoundByIndex.last
        XCTAssertNotNil(item)
        item?.tap()
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// Without a day plan: Start A, change to B, back to the first desktop.
    @MainActor
    func testStartChangeAndRestore() {
        let app = launchPhone("empty", extra: ["-pc", "ready"])
        capture(app, "pc-closed-dark")
        swipeIn(app)
        expect(app, "pc-status", "PC bereit")
        expect(app, "pc-note", "2 Monitore · 2 Fenster")
        expect(app, "pc-action", "Workspace starten")
        capture(app, "pc-ready-dark")

        tap(app.buttons["pc-action"])
        expect(app, "pc-note", "Warte auf Bestätigung vom PC …", timeout: 2)
        XCTAssertFalse(app.buttons["pc-action"].isEnabled)
        expect(app, "pc-note", "Auf dem PC aktiv")
        expect(app, "pc-action", "Workspace beenden")
        capture(app, "pc-active-dark")

        // Choosing only shows another picture.
        choose(app, "Studium")
        expect(app, "pc-note", "Aktiv am PC · Personal OS")
        expect(app, "pc-action", "Workspace wechseln")
        capture(app, "pc-other-dark")
        tap(app.buttons["pc-action"])
        expect(app, "pc-note", "Auf dem PC aktiv")

        // Can be called off.
        tap(app.buttons["pc-action"])
        XCTAssertTrue(app.buttons["pc-restore"].waitForExistence(timeout: 5))
        capture(app, "pc-ending-dark")
        tap(app.buttons["pc-back"])
        expect(app, "pc-action", "Workspace beenden")
        tap(app.buttons["pc-action"])
        tap(app.buttons["pc-restore"])
        expect(app, "pc-note", "Desktop wiederhergestellt")
        expect(app, "pc-action", "Workspace starten")
        capture(app, "pc-restored-dark")
    }

    @MainActor
    func testTheCardClosesByTapAndSwipe() {
        let app = launchPhone("empty", appearance: "light", extra: ["-pc", "active"])
        swipeIn(app)
        capture(app, "pc-active-light")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
        XCTAssertTrue(card(app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["try-example"].isHittable)

        swipeIn(app)
        let name = elements(app, "pc-note").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        name.press(forDuration: 0.05, thenDragTo: name.withOffset(CGVector(dx: 280, dy: 0)))
        XCTAssertTrue(card(app).waitForNonExistence(timeout: 5))

        swipeIn(app)
        tap(app.buttons["pc-close"])
        XCTAssertTrue(card(app).waitForNonExistence(timeout: 5))
    }

    /// The pill leads to the same card. Block and workspace end independently.
    @MainActor
    func testTheBlockLeadsToItsWorkspace() {
        let app = launchPhone("empty", extra: ["-pc", "ready"])
        tap(app.buttons["try-example"])
        let pill = app.buttons["run-workspace"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        let workspace = pill.label
        advance(app, "Block starten", then: "Block beenden")
        capture(app, "pc-pill-dark")
        tap(pill)
        expect(app, "pc-action", "Workspace starten")
        XCTAssertEqual("Workspace \(app.buttons["pc-workspace"].firstMatch.value as? String ?? "")", workspace)
        tap(app.buttons["pc-action"])
        expect(app, "pc-action", "Workspace beenden")
        tap(app.buttons["pc-close"])
        XCTAssertTrue(card(app).waitForNonExistence(timeout: 5))
        XCTAssertEqual(pill.value as? String, "Aktiv auf dem PC")
        capture(app, "pc-pill-active-dark")
        advance(app, "Block beenden", then: "Pause beenden")
        XCTAssertEqual(pill.value as? String, "Aktiv auf dem PC")
        capture(app, "pc-pill-pause-dark")
    }

    @MainActor
    func testWhatCannotBeControlledSaysWhy() {
        for (kind, status, note) in [
            ("locked", "PC gesperrt", "Am PC entsperren, um ihn zu steuern."),
            ("offline", "PC offline", "Zuletzt gespeicherte Anordnung"),
        ] {
            let app = launchPhone("empty", extra: ["-pc", kind])
            swipeIn(app)
            expect(app, "pc-status", status)
            expect(app, "pc-note", note)
            expect(app, "pc-action", "Steuerung nicht verfügbar")
            XCTAssertFalse(app.buttons["pc-action"].isEnabled)
            capture(app, "pc-\(kind)-dark")
        }
        for (kind, extra, text) in [
            ("unknown", [], "Gerade keine Verbindung."),
            ("none", [], "Speichere am PC eine Anordnung."),
            ("ready", ["-missingTables", "YES"], "In deiner Datenbank fehlt"),
        ] {
            let app = launchPhone("empty", extra: ["-pc", kind] + extra)
            swipeIn(app)
            let element = elements(app, "pc-note").firstMatch
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", text), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 10), .completed, element.label)
            XCTAssertFalse(app.buttons["pc-action"].exists)
            capture(app, "pc-\(extra.isEmpty ? kind : "missing")-dark")
        }
    }

    @MainActor
    func testPartialSuccessLandscapeAndLargeText() {
        var app = launchPhone("empty", appearance: "light", extra: ["-pc", "partial"])
        turn(.landscapeLeft)
        swipeIn(app)
        capture(app, "pc-ready-landscape-light")
        tap(app.buttons["pc-action"])
        expect(app, "pc-note", "1 von 2 Fenstern angeordnet")
        capture(app, "pc-partial-landscape-light")
        turn(.portrait)
        app = launchPhone("empty", textSize: "UICTContentSizeCategoryAccessibilityL", extra: ["-pc", "active"])
        swipeIn(app)
        XCTAssertTrue(app.buttons["pc-action"].waitForExistence(timeout: 5))
        capture(app, "pc-large-text-dark")
    }
}

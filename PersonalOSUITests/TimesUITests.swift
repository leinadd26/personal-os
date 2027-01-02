import XCTest

/// The times of a day on the iPad: the forecast below the blocks and the wishes at the anchors.
final class TimesUITests: XCTestCase {
    @MainActor func testScreenshotsLight() { captureAll("light") }
    @MainActor func testScreenshotsDark() { captureAll("dark") }

    @MainActor
    private func captureAll(_ appearance: String) {
        for (orientation, name) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            let app = launch("timed", orientation: orientation, appearance: appearance)
            capture(app, "times-planning-\(name)-\(appearance)")
            tap(app.buttons.matching(identifier: "phase-start").element(boundBy: 1))
            XCTAssertTrue(app.buttons["phase-done"].waitForExistence(timeout: 5))
            capture(app, "times-wheel-\(name)-\(appearance)")
            tap(app.buttons["phase-done"])
            XCTAssertTrue(app.buttons["phase-done"].waitForNonExistence(timeout: 5))
            app.buttons["plan-mode"].tap()
            capture(app, "times-overview-\(name)-\(appearance)")
        }
    }

    /// 09:00 and twice 90 minutes end at 12:15, twice 120 minutes at 13:15, and back.
    @MainActor
    func testLongerBlocksPushTheAnchorAndLetItGoBack() {
        let app = launch("timed", orientation: .portrait)
        XCTAssertEqual(times(app).prefix(3), ["etwa 09:00 Uhr bis 10:30 Uhr", "etwa 10:45 Uhr bis 12:15 Uhr", "etwa 13:00 Uhr bis 15:00 Uhr"])
        XCTAssertEqual(hints(app), ["Frühestens 12:15 · 45 min frei", "Frühestens 15:00 · 1 h frei"])

        setDuration(app, 0, 120)
        setDuration(app, 1, 120)
        XCTAssertEqual(hints(app).first, "Auf 13:15 verschoben · Wunschzeit 13:00")
        XCTAssertEqual(times(app)[2], "etwa 13:15 Uhr bis 15:15 Uhr")
        capture(app, "times-moved-portrait-light")
        app.buttons["plan-mode"].tap()
        capture(app, "times-moved-overview-portrait-light")
        XCTAssertEqual(hints(app).first, "Auf 13:15 verschoben · Wunschzeit 13:00")
        app.buttons["plan-mode"].tap()
        XCTAssertTrue(app.buttons["Dauer"].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)

        setDuration(app, 0, 90)
        setDuration(app, 1, 90)
        XCTAssertEqual(hints(app).first, "Frühestens 12:15 · 45 min frei")

        // The buffer of sport counts as well.
        tap(app.buttons["Sportpuffer"].firstMatch)
        tap(app.buttons["1 h 30 min"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(hints(app).last, "Frühestens 14:30 · 1 h 30 min frei")
    }

    /// Nothing before the end of the phase before it can be chosen.
    @MainActor
    func testTheWheelStopsAtTheEarliestTime() {
        let app = launch("timed")
        let start = app.buttons.matching(identifier: "phase-start").element(boundBy: 1)
        tap(start)
        let hour = app.pickerWheels.element(boundBy: 0), minute = app.pickerWheels.element(boundBy: 1)
        XCTAssertTrue(hour.waitForExistence(timeout: 5))
        minute.adjust(toPickerWheelValue: "05")
        hour.adjust(toPickerWheelValue: "12")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual([hour, minute].map { $0.value as? String }, ["12", "15"])
        capture(app, "times-wheel-earliest")
        hour.adjust(toPickerWheelValue: "14")
        minute.adjust(toPickerWheelValue: "30")
        tap(app.buttons["phase-done"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(start.value as? String, "14:30 Uhr")
        XCTAssertEqual(times(app).first { $0.contains("14:30") }, "etwa 14:30 Uhr bis 16:30 Uhr")

        tap(start)
        tap(app.buttons["phase-clear"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(start.value as? String, "12:15 Uhr", "Without a wish it follows the phase before it")
    }

    @MainActor
    func testTimesSurviveARestart() {
        var app = launch("stored", orientation: .portrait, extra: ["-resetPlans", "YES"])
        XCTAssertEqual(times(app), [], "A new day has no invented times")
        tap(app.buttons.matching(identifier: "phase-start").firstMatch)
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "10")
        tap(app.buttons["phase-done"])
        XCTAssertTrue(app.buttons["phase-done"].waitForNonExistence(timeout: 5))
        let sport = elements(app, "palette-sport").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let slot = elements(app, "slot").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        sport.press(forDuration: 0.6, thenDragTo: slot, withVelocity: 250, thenHoldForDuration: 0.8)
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(times(app), ["etwa 10:00 Uhr bis 12:00 Uhr"])
        app.terminate()
        app = launch("stored", orientation: .portrait, extra: ["-resetPlans", "NO"])
        XCTAssertEqual(times(app), ["etwa 10:00 Uhr bis 12:00 Uhr"])
    }

    @MainActor
    func testReorderingReckonsAnew() throws {
        let app = launch("timed", orientation: .portrait)
        setDuration(app, 1, 45)
        XCTAssertEqual(Array(try order(app).prefix(4)), ["A", "90", "45", "A"])
        reorder(blocks(app).element(boundBy: 0), dy: 140)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(Array(try order(app).prefix(4)), ["A", "45", "90", "A"])
        XCTAssertEqual(times(app).first, "etwa 09:00 Uhr bis 09:45 Uhr")
    }

    // MARK: Helpers

    /// From top to bottom, in one snapshot.
    @MainActor
    private func labels(_ app: XCUIApplication, _ identifier: String) -> [String] {
        func all(_ element: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] { [element] + element.children.flatMap { all($0) } }
        guard let snapshot = try? app.snapshot() else { return [] }
        return all(snapshot).filter { $0.identifier == identifier }.sorted { $0.frame.minY < $1.frame.minY }.map(\.label)
    }

    @MainActor private func times(_ app: XCUIApplication) -> [String] { labels(app, "block-time") }
    @MainActor private func hints(_ app: XCUIApplication) -> [String] { labels(app, "phase-hint") }

    @MainActor
    private func setDuration(_ app: XCUIApplication, _ index: Int, _ minutes: Int) {
        tap(app.buttons.matching(NSPredicate(format: "label == 'Dauer'")).element(boundBy: index))
        let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(minutes) Minuten")).firstMatch
        tap(option)
        XCTAssertTrue(option.waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
    }
}

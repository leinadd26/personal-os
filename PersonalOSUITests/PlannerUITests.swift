import XCTest

/// Planning several days: navigation, calendar, templates, anchor symbols and what is kept on the device.
final class PlannerUITests: XCTestCase {
    private let december = ["-now", "2026-12-16T10:00:00"]

    // MARK: Screenshots

    @MainActor func testCalendarScreenshotsLight() { captureCalendar("light") }
    @MainActor func testCalendarScreenshotsDark() { captureCalendar("dark") }

    @MainActor
    private func captureCalendar(_ appearance: String) {
        for (orientation, name) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            let app = launch("month", orientation: orientation, appearance: appearance, extra: december)
            tap(app.buttons["destination-calendar"])
            XCTAssertTrue(app.buttons["day-2026-12-01"].waitForExistence(timeout: 5))
            capture(app, "planner-month-\(name)-\(appearance)")

            // Whatever the days contain, all cells keep the same size.
            let sizes = (1...31).map { app.buttons[String(format: "day-2026-12-%02d", $0)].frame.size }
            for size in sizes {
                XCTAssertEqual(size.width, sizes[0].width, accuracy: 1)
                XCTAssertEqual(size.height, sizes[0].height, accuracy: 1)
            }

            tap(app.buttons["day-2026-12-24"])
            XCTAssertTrue(app.buttons["back-to-calendar"].waitForExistence(timeout: 5))
            capture(app, "planner-20-blocks-\(name)-\(appearance)")
        }
    }

    // MARK: Navigation

    @MainActor
    func testCalendarOpensDaysAndRemembersWhereItWas() {
        let app = launch("month", extra: december)
        XCTAssertTrue(app.buttons["destination-today"].isSelected)
        tap(app.buttons["destination-tomorrow"])
        XCTAssertTrue(app.staticTexts["Donnerstag, 17. Dezember"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["back-to-calendar"].exists)

        tap(app.buttons["destination-calendar"])
        tap(app.buttons["month-next"])
        XCTAssertTrue(app.staticTexts["Januar 2027"].waitForExistence(timeout: 5))
        tap(app.buttons["day-2027-01-20"])
        XCTAssertTrue(app.staticTexts["Mittwoch, 20. Januar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["plan-mode"].exists)
        tap(app.buttons["back-to-calendar"])
        XCTAssertTrue(app.staticTexts["Januar 2027"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["day-2027-01-20"].isSelected)
        capture(app, "planner-month-return")

        // Past days can only be looked at.
        tap(app.buttons["month-previous"])
        tap(app.buttons["day-2026-12-07"])
        XCTAssertTrue(elements(app, "past-status").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["plan-mode"].exists)
        XCTAssertEqual(blocks(app).count, 3)
        capture(app, "planner-past-day")
        tap(app.buttons["back-to-calendar"])
        tap(app.buttons["day-2026-12-02"])
        XCTAssertTrue(app.staticTexts["Kein Plan"].waitForExistence(timeout: 5))
        capture(app, "planner-past-empty")
    }

    // MARK: Templates

    @MainActor
    func testTemplateAsksBeforeReplacing() throws {
        let app = launch("filled")
        let before = try order(app)
        chooseTemplate(app, "Lerntag")
        XCTAssertTrue(app.buttons["Abbrechen"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "planner-template-question")
        app.buttons["Abbrechen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Plan ersetzen"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(try order(app), before)

        chooseTemplate(app, "Lerntag")
        tap(app.buttons["Plan ersetzen"].firstMatch)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(Array(try order(app).prefix(5)), ["A", "90", "60", "A", "45"])
        capture(app, "planner-template-applied")

        // The other day is still untouched, so it is filled at once.
        tap(app.buttons["destination-tomorrow"])
        XCTAssertTrue(elements(app, "slot").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(blocks(app).count, 0)
        chooseTemplate(app, "Projekttag")
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Plan ersetzen"].exists)
    }

    @MainActor
    private func chooseTemplate(_ app: XCUIApplication, _ name: String) {
        tap(app.buttons["templates"])
        tap(app.buttons[name].firstMatch)
    }

    // MARK: Anchor symbols

    @MainActor
    func testAnchorSymbolIsChosenByTappingAndMovedByHolding() throws {
        var app = launch("filled")
        let symbol = { (app: XCUIApplication, index: Int) in app.buttons.matching(identifier: "anchor-symbol").element(boundBy: index) }
        XCTAssertEqual(symbol(app, 1).value as? String, "Besteck")
        tap(symbol(app, 1))
        XCTAssertTrue(app.buttons["symbol-fork.knife"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["symbol-fork.knife"].isSelected)
        capture(app, "planner-symbols")
        app.buttons["symbol-sun.max"].tap()
        XCTAssertTrue(app.buttons["symbol-sun.max"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(symbol(app, 1).value as? String, "Sonne")
        XCTAssertEqual(Array(try order(app).prefix(6)), ["A", "90", "45", "A", "S", "60"])

        // Holding the very same spot moves the anchor and opens nothing.
        for attempt in 1...4 {
            app = launch("filled")
            let start = symbol(app, 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.9, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -150)), withVelocity: 200, thenHoldForDuration: 1.5)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertFalse(app.buttons["symbol-sun.max"].exists)
            XCTAssertEqual(Array(try order(app).prefix(6)), ["A", "90", "A", "45", "S", "60"], "Attempt \(attempt)")
        }

        // Finished days show the symbol, but offer nothing.
        app.buttons["plan-mode"].tap()
        XCTAssertTrue(elements(app, "palette-anchor").firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "anchor-symbol").count, 0)
    }

    @MainActor
    func testTheLastAnchorStaysAboveTheKeyboardWhileRenaming() {
        let app = launch("filled")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        tapName(app, "Abendessen")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        let field = app.textFields.firstMatch
        capture(app, "planner-rename-last-anchor")
        XCTAssertLessThan(field.frame.maxY, keyboard.frame.minY)
        XCTAssertGreaterThan(field.frame.minY, app.buttons["plan-mode"].frame.maxY)
        app.typeText(" spät\n")
        XCTAssertTrue(app.buttons["Abendessen spät"].waitForExistence(timeout: 5))
    }

    /// The page may go away at any moment while a name is being typed; the name is kept.
    @MainActor
    func testLeavingTheDayWhileTyping() {
        let app = launch("empty")
        for round in 1...6 {
            let typed = String(repeating: "x", count: round)
            tapName(app, "Frühstück" + String(repeating: "x", count: round - 1))
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
            app.typeText("x")
            let target = round.isMultiple(of: 2) ? "destination-calendar" : "destination-tomorrow"
            tap(app.buttons[target])
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
            tap(app.buttons["destination-today"])
            XCTAssertTrue(app.buttons["Frühstück" + typed].waitForExistence(timeout: 5), "Round \(round)")
        }
    }

    // MARK: Kept on the device

    @MainActor
    func testPlansSurviveARestart() {
        var app = launch("stored", extra: december + ["-resetPlans", "YES"])
        tap(app.buttons.matching(identifier: "anchor-symbol").firstMatch)
        tap(app.buttons["symbol-house"])
        tap(app.buttons["destination-tomorrow"])
        chooseTemplate(app, "Lerntag")
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        tap(app.buttons["plan-mode"])
        app.terminate()

        app = launch("stored", extra: december)
        XCTAssertTrue(app.buttons["destination-today"].isSelected)
        XCTAssertEqual(app.buttons.matching(identifier: "anchor-symbol").firstMatch.value as? String, "Haus")
        XCTAssertEqual(blocks(app).count, 0)
        tap(app.buttons["destination-tomorrow"])
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit plan"].exists)
        tap(app.buttons["destination-calendar"])
        capture(app, "planner-after-restart")
        XCTAssertTrue(app.buttons["day-2026-12-17"].label.contains("Geplant"))
        XCTAssertTrue(app.buttons["day-2026-12-16"].label.contains("Entwurf"))
    }

    /// The clock really runs over midnight and the turn of the year while the app is open.
    @MainActor
    func testMidnightOpensThePlannedDay() {
        var app = launch("stored", extra: ["-now", "2026-12-31T12:00:00", "-resetPlans", "YES"])
        tap(app.buttons["destination-tomorrow"])
        chooseTemplate(app, "Ruhiger Tag")
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        tap(app.buttons["plan-mode"])
        app.terminate()

        app = launch("stored", extra: ["-now", "2026-12-31T23:59:15"])
        XCTAssertTrue(app.staticTexts["Donnerstag, 31. Dezember"].exists)
        tapName(app, "Frühstück")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText(" 2026")

        XCTAssertTrue(app.staticTexts["Freitag, 1. Januar"].waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["destination-today"].isSelected)
        XCTAssertTrue(app.buttons["Edit plan"].waitForExistence(timeout: 5))
        XCTAssertTrue(blocks(app).firstMatch.exists)
        capture(app, "planner-after-midnight")

        // The open name went to the day on which it was typed.
        tap(app.buttons["destination-calendar"])
        tap(app.buttons["month-previous"])
        tap(app.buttons["day-2026-12-31"])
        XCTAssertTrue(app.staticTexts["Frühstück 2026"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["plan-mode"].exists)
    }
}

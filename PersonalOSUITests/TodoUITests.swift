import XCTest

private extension XCTestCase {
    @MainActor
    func expect(_ element: XCUIElement, value: String, line: UInt = #line) {
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 10), .completed, "Shows \(element.exists ? String(describing: element.value) : "nothing")", line: line)
    }

    @MainActor
    func title(_ app: XCUIApplication) -> XCUIElement { elements(app, "todo-title").firstMatch }

    @MainActor
    func waitGone(_ element: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(element.waitForNonExistence(timeout: 8), "Still there", line: line)
    }

    /// Picks an entry of a menu.
    @MainActor
    func choose(_ app: XCUIApplication, _ picker: String, _ entry: String) {
        tap(elements(app, picker).firstMatch)
        tap(app.buttons[entry].firstMatch)
        Thread.sleep(forTimeInterval: 0.8)
    }
}

/// To-dos on the iPhone.
final class PhoneTodoUITests: XCTestCase {
    @MainActor
    func testQuickEntryFromTheControl() {
        // Cold: the field is ready without a tap.
        let app = launchPhone("overview", extra: ["-capture", "YES"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        capture(app, "todos-iphone-capture")
        app.typeText("Geschirr")
        // Again while it is open: the draft stays, and there is only one.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(elements(app, "todo-title").count, 1)
        XCTAssertEqual(title(app).value as? String, "Geschirr")
        title(app).tap()
        app.typeText("spüler\n")
        waitGone(title(app))
        expect(app.buttons["todos"], value: "1 offen")

        // Warm, over a running block, and cancelled
        advance(app, "Block starten", then: "Block beenden")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        XCTAssertTrue(title(app).waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["todo-save"].isEnabled)
        app.typeText("Doch nicht")
        tap(app.buttons["todo-cancel"])
        waitGone(title(app))
        expect(app.buttons["todos"], value: "1 offen")
        XCTAssertEqual(runAction(app), "Block beenden")
    }

    /// What a tap on the widget does, from a cold start, over a running block and over a draft.
    @MainActor
    func testTheListFromTheWidget() {
        var app = launchPhone("overview", extra: ["-todos", "many", "-widgetTap", "1"])
        XCTAssertTrue(app.buttons["todos-close"].waitForExistence(timeout: 10))
        // What is left over from another day, without a time, comes before today's without one.
        let laundry = app.buttons["todo-Wäsche aufhängen"], books = app.buttons["todo-Bücher zurückgeben"]
        XCTAssertTrue(books.exists && laundry.frame.minY < books.frame.minY)
        XCTAssertTrue(books.label.contains("Offen seit"), books.label)
        capture(app, "todos-iphone-from-widget")
        tap(app.buttons["todos-close"])
        waitGone(app.buttons["todos-close"])
        advance(app, "Block starten", then: "Block beenden")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        XCTAssertTrue(app.buttons["todos-close"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "todos-close").count, 1)
        tap(app.buttons["todos-close"])
        waitGone(app.buttons["todos-close"])
        XCTAssertEqual(runAction(app), "Block beenden")

        app = launchPhone("overview", extra: ["-todos", "few", "-widgetTap", "2"])
        tap(app.buttons["todos"])
        tap(app.buttons["todo-new"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Halb geschr")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(title(app).value as? String, "Halb geschr")
        XCTAssertEqual(elements(app, "todo-title").count, 1)

        // The form alone, then the list below it
        app = launchPhone("overview", extra: ["-todos", "few", "-capture", "YES", "-widgetTap", "2"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Halb geschr")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        Thread.sleep(forTimeInterval: 4)
        capture(app, "todos-iphone-widget-draft")
        XCTAssertEqual(title(app).value as? String, "Halb geschr")
        XCTAssertEqual(elements(app, "todo-title").count, 1)
        tap(app.buttons["todo-cancel"])
        waitGone(title(app))
        XCTAssertTrue(app.buttons["todos-close"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheListFromAddingToUndo() {
        let app = launchPhone("overview", extra: ["-undoSeconds", "12"])
        let pill = app.buttons["todos"]
        expect(pill, value: "Nichts offen")
        capture(app, "todos-iphone-none")
        tap(pill)
        XCTAssertTrue(elements(app, "todos-empty").firstMatch.waitForExistence(timeout: 5))
        capture(app, "todos-iphone-sheet-empty")
        tap(app.buttons["todo-new"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Fenster putzen\n")
        waitGone(title(app))
        tap(app.buttons["todo-tick-Fenster putzen"])
        XCTAssertTrue(app.buttons["todos-done"].waitForExistence(timeout: 5))
        tap(app.buttons["todos-done"])
        Thread.sleep(forTimeInterval: 0.8)
        capture(app, "todos-iphone-sheet-done")
        // A mistake
        tap(app.buttons["todo-tick-Fenster putzen"])
        waitGone(app.buttons["todos-done"])
        // Edited
        tap(app.buttons["todo-Fenster putzen"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 5))
        tap(app.buttons["todo-time-add"])
        tap(app.buttons["todo-choice-done"])
        XCTAssertTrue(app.buttons["todo-time"].waitForExistence(timeout: 5))
        capture(app, "todos-iphone-edit")
        tap(app.buttons["todo-save"])
        waitGone(title(app))
        // Deleted and brought back
        app.buttons["todo-Fenster putzen"].swipeLeft()
        if app.buttons["Löschen"].waitForExistence(timeout: 3) { app.buttons["Löschen"].tap() }
        waitGone(app.buttons["todo-Fenster putzen"])
        capture(app, "todos-iphone-undo")
        tap(app.buttons["undo"])
        XCTAssertTrue(app.buttons["todo-Fenster putzen"].waitForExistence(timeout: 5))
        tap(app.buttons["todos-close"])
        expect(pill, value: "1 offen")
        capture(app, "todos-iphone-one")
    }

    private var atTen: [String] { ["-now", "2026-12-29T10:26:00", "-reminders", "allowed"] }

    /// The time is taken from the text: marked, set and gone from the name, with nothing but Return.
    @MainActor
    func testAWrittenTimeIsTakenOver() {
        let app = launchPhone("overview", extra: atTen + ["-capture", "YES"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Geschirrspüler 12 uhr")
        expect(app.buttons["todo-time"], value: "12:00 Uhr")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        capture(app, "todos-iphone-recognized")
        // Corrected in the text, and back
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        app.typeText("r")
        expect(app.buttons["todo-time"], value: "12:00 Uhr")
        app.typeText("\n")
        waitGone(title(app))
        tap(app.buttons["todos"])
        let row = app.buttons["todo-Geschirrspüler"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, "Geschirrspüler, 12:00 Uhr")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'todo-tick-'")).count, 1)
        capture(app, "todos-iphone-sheet-one")

        // By hand: one tap opens the wheel, going back changes nothing.
        tap(app.buttons["todo-new"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Wäsche aufhängen")
        tap(app.buttons["todo-time-add"])
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        waitGone(app.keyboards.firstMatch)
        capture(app, "todos-iphone-wheel")
        tap(app.buttons["todo-choice-cancel"])
        waitGone(wheel)
        XCTAssertTrue(app.buttons["todo-time-add"].exists)
        XCTAssertFalse(app.buttons["todo-time"].exists)
        tap(app.buttons["todo-time-add"])
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        let shown = wheel.value as? String ?? ""
        XCTAssertTrue(shown.contains("11"), "Starts at \(shown)")
        wheel.adjust(toPickerWheelValue: "13")
        tap(app.buttons["todo-choice-done"])
        expect(app.buttons["todo-time"], value: "13:00 Uhr")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard waits for a tap")
        capture(app, "todos-iphone-chosen")
        tap(app.buttons["todo-day"])
        XCTAssertTrue(elements(app, "todo-calendar").firstMatch.waitForExistence(timeout: 5))
        capture(app, "todos-iphone-calendar")
        tap(app.buttons["todo-choice-cancel"])
        tap(app.buttons["todo-save"])
        waitGone(title(app))
        XCTAssertEqual(app.buttons["todo-Wäsche aufhängen"].label, "Wäsche aufhängen, 13:00 Uhr")
    }

    /// With the button instead of Return, from outside and from the list. The app has to go on answering.
    @MainActor
    func testAddingWithTheButton() {
        let app = launchPhone("overview", extra: ["-now", "2026-12-29T10:26:00", "-reminders", "undecided", "-capture", "YES"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Geschirrspüler 12:00")
        tap(app.buttons["todo-save"])
        waitGone(title(app))
        expect(app.buttons["todos"], value: "1 offen")
        tap(app.buttons["todos"])
        for (index, name) in ["Wäsche 13:00", "Fenster", "Müll um 14 Uhr", "Bad", "Küche", "Flur"].enumerated() {
            tap(app.buttons["todo-new"])
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
            app.typeText(name)
            tap(app.buttons["todo-save"])
            waitGone(title(app))
            XCTAssertTrue(app.buttons["todo-tick-\(name.split(separator: " ")[0])"].waitForExistence(timeout: 5))
            if index % 2 == 1 { capture(app, "todos-iphone-sheet-\(index + 2)rows") }
        }
        tap(app.buttons["todos-close"])
        expect(app.buttons["todos"], value: "7 offen")
    }

    /// The Action Button is only quick if the keyboard is there every time.
    @MainActor
    func testTheKeyboardIsThereAfterEveryColdStart() {
        for round in 1...5 {
            let app = launchPhone("overview", extra: ["-capture", "YES"])
            if !app.keyboards.firstMatch.waitForExistence(timeout: 10) {
                // Says what is missing: the form, its focus or only the keys.
                capture(app, "todos-iphone-nokeyboard-\(round)")
                let field = title(app), hasFocus = field.exists && field.value(forKey: "hasKeyboardFocus") as? Bool == true
                return XCTFail("Round \(round): form \(field.exists), focus \(hasFocus)")
            }
            app.typeText("Milch")
            XCTAssertEqual(title(app).value as? String, "Milch")
            // Closing right away must not bring the keyboard back.
            tap(app.buttons["todo-cancel"])
            waitGone(title(app))
            waitGone(app.keyboards.firstMatch)
            app.terminate()
        }
    }

    /// Another time on the wheel replaces the written one for good, and without a time nothing reminds.
    @MainActor
    func testChoosingReplacesWhatWasWritten() {
        let app = launchPhone("overview", extra: ["-now", "2026-12-29T10:26:00", "-reminders", "denied", "-capture", "YES"])
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Friseur Samstag um 12 Uhr anrufen")
        expect(app.buttons["todo-time"], value: "12:00 Uhr")
        XCTAssertTrue(elements(app, "todo-muted").firstMatch.waitForExistence(timeout: 5))
        capture(app, "todos-iphone-muted")
        tap(app.buttons["todo-time-remove"])
        XCTAssertTrue(app.buttons["todo-time-add"].waitForExistence(timeout: 5))
        XCTAssertEqual(title(app).value as? String, "Friseur Samstag anrufen")
        XCTAssertEqual(app.buttons["todo-day"].value as? String, "Samstag, 2. Januar")
        // Too late today
        title(app).tap()
        app.typeText(" heute um 9 Uhr")
        capture(app, "todos-iphone-two-days")
        tap(app.buttons["todo-cancel"])
        waitGone(title(app))
    }

    @MainActor
    func testRefusedRemindersAreExplained() {
        let app = launchPhone("overview", extra: ["-todos", "few", "-reminders", "denied"])
        tap(app.buttons["todos"])
        XCTAssertTrue(elements(app, "todos-permission").firstMatch.waitForExistence(timeout: 5))
        capture(app, "todos-iphone-denied")
    }

    @MainActor
    func testScreenshots() {
        for look in ["light", "dark"] {
            let app = launchPhone("overview", appearance: look, extra: ["-todos", "many"])
            capture(app, "todos-iphone-many-\(look)")
            tap(app.buttons["todos"])
            Thread.sleep(forTimeInterval: 1)
            capture(app, "todos-iphone-sheet-\(look)")
            tap(app.buttons["todos-close"])
            waitGone(app.buttons["todos-close"])
            advance(app, "Block starten", then: "Block beenden")
            capture(app, "todos-iphone-running-\(look)")
        }
        for (size, name) in [("UICTContentSizeCategoryXXXL", "large"), ("UICTContentSizeCategoryAccessibilityXL", "huge")] {
            let app = launchPhone("overview", textSize: size, extra: ["-todos", "many"])
            capture(app, "todos-iphone-\(name)")
            tap(app.buttons["todos"])
            capture(app, "todos-iphone-sheet-\(name)")
            tap(app.buttons["todo-new"])
            Thread.sleep(forTimeInterval: 1)
            capture(app, "todos-iphone-form-\(name)")
            app.typeText("Unterlagen für die Steuererklärung sortieren und einscannen morgen um 12 Uhr")
            capture(app, "todos-iphone-written-\(name)")
        }
        let app = launchPhone("empty", extra: ["-todos", "few"])
        capture(app, "todos-iphone-noplan")
    }

    /// For a recording: the light at the start, after adding and when a pause begins.
    @MainActor
    func testTheLight() {
        let app = launchPhone("overview", extra: ["-todos", "few"])
        Thread.sleep(forTimeInterval: 6)
        advance(app, "Block starten", then: "Block beenden")
        Thread.sleep(forTimeInterval: 2)
        advance(app, "Block beenden", then: "Pause beenden")
        Thread.sleep(forTimeInterval: 3)
    }
}

/// Planner, calendar and routines on the iPad.
final class PadTodoUITests: XCTestCase {
    @MainActor
    func testThePopoverLeavesThePlanAlone() {
        let app = launch("filled")
        let count = blocks(app).count, frame = blocks(app).firstMatch.frame
        let pill = app.buttons["todos"]
        expect(pill, value: "Nichts offen")
        tap(pill)
        let field = app.textViews["todo-quick"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        // Like a finger, wherever the text would stand.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("Wäsche aufhängen\n")
        expect(pill, value: "1 offen")
        // The next one follows without another tap. A written time counts here too.
        app.typeText("Geschirrspüler 23:59 Uhr")
        capture(app, "todos-ipad-recognized")
        app.typeText("\n")
        XCTAssertTrue(app.buttons["todo-Geschirrspüler"].waitForExistence(timeout: 5))
        capture(app, "todos-ipad-popover")
        tap(app.buttons["todo-Wäsche aufhängen"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 5))
        capture(app, "todos-ipad-edit")
        tap(app.buttons["todo-delete"])
        waitGone(title(app))
        waitGone(app.buttons["todo-Wäsche aufhängen"])
        tap(app.buttons["todo-tick-Geschirrspüler"])
        XCTAssertTrue(app.buttons["todos-done"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).tap()
        waitGone(field)
        expect(pill, value: "Nichts offen")
        XCTAssertEqual(blocks(app).count, count)
        XCTAssertEqual(blocks(app).firstMatch.frame, frame)
    }

    @MainActor
    func testTheCalendarSwitchesAndRemembers() {
        let app = launch("month", extra: ["-todos", "many"])
        tap(app.buttons["destination-calendar"])
        XCTAssertTrue(app.buttons["month-content"].waitForExistence(timeout: 5))
        capture(app, "todos-month-blocks")
        choose(app, "month-content", "To-dos")
        XCTAssertEqual(app.buttons["month-content"].value as? String, "To-dos")
        capture(app, "todos-month-names")
        tap(app.buttons["destination-today"])
        XCTAssertTrue(app.buttons["todos"].waitForExistence(timeout: 5))
        tap(app.buttons["destination-calendar"])
        XCTAssertTrue(app.buttons["month-content"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["month-content"].value as? String, "To-dos")
    }

    @MainActor
    func testARoutineIsBuilt() {
        let app = launch("filled")
        tap(app.buttons["Bibliothek"].firstMatch)
        tap(app.buttons["section-routines"])
        XCTAssertTrue(app.buttons["add-routine"].waitForExistence(timeout: 5))
        capture(app, "routines-empty")
        tap(app.buttons["add-routine"])
        Thread.sleep(forTimeInterval: 1)
        app.typeText("Handtuch wechseln\n")
        XCTAssertTrue(elements(app, "routine-repeat").firstMatch.waitForExistence(timeout: 8))
        capture(app, "routines-new")
        choose(app, "routine-repeat", "Eigener Rhythmus …")
        XCTAssertTrue(app.textFields["routine-count"].waitForExistence(timeout: 5))
        choose(app, "routine-unit", "Tag")
        for _ in 0..<3 { tap(app.buttons["routine-more"]) }
        XCTAssertEqual(app.textFields["routine-count"].value as? String, "4")
        choose(app, "routine-basis", "Nach Erledigung")
        XCTAssertEqual(elements(app, "routine-date").count, 4)
        capture(app, "routines-custom")
        // Paused as a whole and back
        tap(app.buttons["more"].firstMatch)
        tap(app.buttons["Pausieren"].firstMatch)
        XCTAssertTrue(app.buttons["routine-resume"].waitForExistence(timeout: 5))
        capture(app, "routines-paused")
        tap(app.buttons["routine-resume"])
        waitGone(app.buttons["routine-resume"])
        // It is on today's list.
        tap(app.buttons["Planer"].firstMatch)
        expect(app.buttons["todos"], value: "1 offen")
    }

    @MainActor
    func testScreenshots() {
        for (look, orientation, name) in [("light", UIDeviceOrientation.landscapeLeft, "light"), ("dark", .portrait, "portrait-dark")] {
            let app = launch("filled", orientation: orientation, appearance: look, extra: ["-todos", "many"])
            capture(app, "todos-ipad-planning-\(name)")
            tap(app.buttons["todos"])
            Thread.sleep(forTimeInterval: 1)
            capture(app, "todos-ipad-many-\(name)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.95)).tap()
            tap(app.buttons["destination-calendar"])
            choose(app, "month-content", "To-dos")
            capture(app, "todos-ipad-month-\(name)")
            tap(app.buttons["Bibliothek"].firstMatch)
            tap(app.buttons["section-routines"])
            Thread.sleep(forTimeInterval: 1)
            capture(app, "routines-ipad-\(name)")
        }
    }
}

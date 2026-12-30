import XCTest

/// The library: activities, workspaces, templates and their way into the planner.
final class LibraryUITests: XCTestCase {
    // MARK: Screenshots

    @MainActor func testScreenshotsLight() { captureAll("light") }
    @MainActor func testScreenshotsDark() { captureAll("dark") }

    @MainActor
    private func captureAll(_ appearance: String) {
        for (orientation, name) in [(UIDeviceOrientation.landscapeLeft, "landscape"), (.portrait, "portrait")] {
            let status = ["-pc", appearance == "dark" ? "active" : "offline"]
            let app = launch("filled", orientation: orientation, appearance: appearance, extra: status)
            let suffix = "\(name)-\(appearance)"
            open(app, "activities")
            capture(app, "library-activities-\(suffix)")
            open(app, "workspaces")
            capture(app, "library-workspaces-\(suffix)")
            tap(app.buttons["entry-Studium"])
            capture(app, "library-workspace-split-\(suffix)")
            open(app, "templates")
            capture(app, "library-templates-\(suffix)")
            tap(app.buttons["entry-Voller Tag"])
            tap(app.buttons["template-mode"])
            capture(app, "library-template-editor-\(suffix)")
        }
    }

    // MARK: Activities

    @MainActor
    func testActivitiesAreAddedRenamedArchivedAndRestored() {
        let app = launch("filled")
        open(app, "activities")
        tap(app.buttons["add-productive"])
        XCTAssertFalse(app.buttons["name-save"].isEnabled)
        type(app, "lernen")
        XCTAssertTrue(app.staticTexts["Diesen Namen gibt es schon."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["name-save"].isEnabled)
        capture(app, "library-name-taken")
        type(app, " neu")
        tap(app.buttons["name-save"])
        XCTAssertTrue(app.buttons["activity-lernen neu"].waitForExistence(timeout: 5))

        tap(app.buttons["activity-Programmieren"])
        clear(app)
        type(app, "Entwickeln")
        tap(app.buttons["name-save"])
        XCTAssertTrue(app.buttons["activity-Entwickeln"].waitForExistence(timeout: 5))

        swipeToArchive(app, app.buttons["activity-Lernen"])
        XCTAssertTrue(app.buttons["activity-Lernen"].waitForNonExistence(timeout: 5))

        // The plan shows the new name and keeps the archived activity, but offers only active ones.
        tap(app.buttons["Planer"].firstMatch)
        let activities = app.buttons.matching(identifier: "Aktivität")
        XCTAssertTrue(activities.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(activities.element(boundBy: 0).value as? String, "Entwickeln")
        XCTAssertEqual(activities.element(boundBy: 1).value as? String, "Lernen")
        activities.element(boundBy: 1).tap()
        XCTAssertTrue(app.buttons["lernen neu"].waitForExistence(timeout: 5))
        XCTAssertFalse(offers(app, "Lernen"))
        XCTAssertFalse(offers(app, "Krafttraining"))
        capture(app, "library-activity-menu")
        app.buttons["lernen neu"].tap()

        open(app, "activities")
        tap(app.buttons["archive"])
        tap(app.buttons["Lernen reaktivieren"])
        XCTAssertTrue(app.staticTexts["Archiv ist leer"].waitForExistence(timeout: 5))
        tap(app.buttons["archive-done"])
        XCTAssertTrue(app.buttons["activity-Lernen"].waitForExistence(timeout: 5))
    }

    // MARK: Workspaces

    @MainActor
    func testWorkspacesShowTheRealArrangementAndCanBeArchived() {
        let app = launch("filled", extra: ["-pc", "active"])
        open(app, "workspaces")
        let status = elements(app, "computer-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("Schreibtisch") && status.label.contains("Bereit"), status.label)
        XCTAssertTrue(elements(app, "workspace-summary").firstMatch.label.contains("2 Monitore · 2 Fenster · Aktiv am PC"))
        XCTAssertEqual(elements(app, "monitor").count, 2)
        XCTAssertTrue(elements(app, "used-in").firstMatch.label.contains("Projekttag"))
        let names = elements(app, "monitor").allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }.map(\.label)
        XCTAssertEqual(names, ["Linker Monitor: Visual Studio Code", "Hauptmonitor: Google Chrome"])
        // The iPad starts nothing.
        XCTAssertFalse(app.buttons["pc-action"].exists)

        // Never saved on the PC, so nothing is made up.
        tap(app.buttons["entry-Zuhause"])
        XCTAssertEqual(title(app), "Zuhause")
        XCTAssertTrue(elements(app, "workspace-empty").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(elements(app, "monitor").count, 0)
        capture(app, "library-workspace-empty")
        tap(app.buttons["more"])
        tap(app.buttons["Umbenennen"].firstMatch)
        clear(app)
        type(app, "Daheim")
        tap(app.buttons["name-save"])
        XCTAssertTrue(app.buttons["entry-Daheim"].waitForExistence(timeout: 5))

        swipeToArchive(app, app.buttons["entry-Personal OS"])
        XCTAssertTrue(app.buttons["entry-Personal OS"].waitForNonExistence(timeout: 5))
        tap(app.buttons["Planer"].firstMatch)
        let workspace = app.buttons["Workspace"].firstMatch
        XCTAssertTrue(workspace.waitForExistence(timeout: 5))
        XCTAssertEqual(workspace.value as? String, "Personal OS")
        workspace.tap()
        XCTAssertTrue(app.buttons["Daheim"].waitForExistence(timeout: 5))
        XCTAssertFalse(offers(app, "Personal OS"))
    }

    // MARK: Templates

    @MainActor
    func testTemplateEditorKeepsNavigationAndDraft() throws {
        let app = launch("filled")
        open(app, "templates")
        tap(app.buttons["entry-Voller Tag"])
        XCTAssertEqual(title(app), "Voller Tag")
        let navigation = { [
            app.buttons["Planer"].firstMatch.frame, app.buttons["Bibliothek"].firstMatch.frame,
            app.buttons["section-activities"].frame, app.buttons["section-workspaces"].frame, app.buttons["section-templates"].frame,
        ] }
        let before = navigation()

        tap(app.buttons["template-mode"])
        // Also in the middle of the transition.
        XCTAssertEqual(navigation(), before)
        XCTAssertTrue(app.buttons["back-to-templates"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["entry-Lerntag"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Speichern"].exists)
        XCTAssertEqual(navigation(), before)
        XCTAssertEqual(title(app), "Voller Tag")

        // Nothing changed: straight back.
        tap(app.buttons["back-to-templates"])
        XCTAssertTrue(app.buttons["entry-Lerntag"].waitForExistence(timeout: 5))
        XCTAssertEqual(navigation(), before)

        // The draft waits while other pages are open.
        tap(app.buttons["entry-Lerntag"])
        tap(app.buttons["template-mode"])
        tap(app.buttons["anchor-symbol"].firstMatch)
        tap(app.buttons["symbol-sun.max"])
        let hasDraft = { app.buttons["anchor-symbol"].firstMatch.waitForExistence(timeout: 5)
            && app.buttons["anchor-symbol"].firstMatch.value as? String == "Sonne" }
        XCTAssertTrue(hasDraft())
        tap(app.buttons["section-activities"])
        tap(app.buttons["section-templates"])
        XCTAssertTrue(hasDraft())
        tap(app.buttons["Planer"].firstMatch)
        XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 5))
        tap(app.buttons["Bibliothek"].firstMatch)
        XCTAssertTrue(hasDraft())

        // Leaving asks first.
        tap(app.buttons["back-to-templates"])
        XCTAssertTrue(app.buttons["Verwerfen"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "library-discard-question")
        tap(app.buttons["Weiter bearbeiten"].firstMatch)
        XCTAssertTrue(hasDraft())
        tap(app.buttons["back-to-templates"])
        tap(app.buttons["Verwerfen"].firstMatch)
        XCTAssertTrue(app.buttons["entry-Lerntag"].waitForExistence(timeout: 5))
        tap(app.buttons["template-mode"])
        XCTAssertTrue(app.buttons["anchor-symbol"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["anchor-symbol"].firstMatch.value as? String, "Tasse")
    }

    @MainActor
    func testTheEditorIsThePlanner() throws {
        let app = launch("filled")
        open(app, "templates")
        tap(app.buttons["entry-Lerntag"])
        tap(app.buttons["template-mode"])
        XCTAssertTrue(elements(app, "palette-sport").firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(Array(try order(app).prefix(5)), ["A", "90", "60", "A", "45"])

        reorder(blocks(app).element(boundBy: 0), dy: 140)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(Array(try order(app).prefix(5)), ["A", "60", "90", "A", "45"])

        let tool = elements(app, "palette-sport").firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = blocks(app).firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.1))
        tool.press(forDuration: 1.5, thenDragTo: target, withVelocity: 400, thenHoldForDuration: 1.5)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(Array(try order(app).prefix(5)), ["A", "60", "S", "90", "A"])

        // Deleting and undoing.
        let block = blocks(app).element(boundBy: 1)
        block.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.25))
            .press(forDuration: 0.02, thenDragTo: block.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.25)), withVelocity: .fast, thenHoldForDuration: 0)
        tap(app.buttons["undo"].firstMatch)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(Array(try order(app).prefix(5)), ["A", "60", "S", "90", "A"])
        capture(app, "library-template-changed")

        tap(app.buttons["template-mode"])
        XCTAssertTrue(app.buttons["entry-Lerntag"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["entry-Lerntag"].isSelected)
        XCTAssertTrue(app.buttons["entry-Lerntag"].label.contains("5 Blöcke"))
        capture(app, "library-template-saved")

        // The planner offers the new version.
        tap(app.buttons["Planer"].firstMatch)
        tap(app.buttons["destination-tomorrow"])
        tap(app.buttons["templates"])
        tap(app.buttons["Lerntag"].firstMatch)
        XCTAssertTrue(blocks(app).firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(Array(try order(app).prefix(5)), ["A", "60", "S", "90", "A"])
    }

    @MainActor
    func testTemplatesAreCreatedDuplicatedRenamedAndArchived() {
        let app = launch("filled")
        open(app, "templates")
        tap(app.buttons["add-template"])
        type(app, "Reisetag")
        tap(app.buttons["name-save"])
        XCTAssertTrue(app.buttons["entry-Reisetag"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["entry-Reisetag"].isSelected)
        XCTAssertTrue(app.buttons["entry-Reisetag"].label.contains("Keine Blöcke"))
        capture(app, "library-template-new")

        tap(app.buttons["entry-Lerntag"])
        tap(app.buttons["more"])
        tap(app.buttons["Duplizieren"].firstMatch)
        XCTAssertTrue(app.buttons["entry-Lerntag Kopie"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["entry-Lerntag Kopie"].isSelected)
        tap(app.buttons["more"])
        tap(app.buttons["Umbenennen"].firstMatch)
        clear(app)
        type(app, "Prüfungstag")
        tap(app.buttons["name-save"])
        XCTAssertTrue(app.buttons["entry-Prüfungstag"].waitForExistence(timeout: 5))
        XCTAssertEqual(title(app), "Prüfungstag")

        swipeToArchive(app, app.buttons["entry-Lerntag"])
        XCTAssertTrue(app.buttons["entry-Lerntag"].waitForNonExistence(timeout: 5))
        tap(app.buttons["Planer"].firstMatch)
        tap(app.buttons["templates"])
        XCTAssertTrue(app.buttons["Prüfungstag"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Lerntag"].exists)
        capture(app, "library-planner-menu")
        app.buttons["Prüfungstag"].firstMatch.tap()
        tap(app.buttons["Abbrechen"].firstMatch)

        open(app, "templates")
        tap(app.buttons["archive"])
        capture(app, "library-archive")
        tap(app.buttons["Lerntag reaktivieren"])
        tap(app.buttons["archive-done"])
        XCTAssertTrue(app.buttons["entry-Lerntag"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testADayBecomesATemplate() throws {
        let app = launch("filled")
        let plan = try order(app)
        let save = {
            self.tap(app.buttons["templates"])
            self.tap(app.buttons["Als Vorlage speichern"].firstMatch)
        }
        save()
        XCTAssertTrue(app.textFields["template-name"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["template-create"].isEnabled)
        capture(app, "library-save-day")
        app.textFields["template-name"].tap()
        app.typeText("Mein Tag")
        tap(app.buttons["template-create"])
        XCTAssertTrue(app.textFields["template-name"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(try order(app), plan)
        XCTAssertTrue(app.buttons["Finish planning"].exists)

        // An open draft of the template that is about to be replaced.
        open(app, "templates")
        XCTAssertTrue(app.buttons["entry-Mein Tag"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["entry-Mein Tag"].label.contains("5 Blöcke"))
        tap(app.buttons["entry-Ruhiger Tag"])
        tap(app.buttons["template-mode"])
        tap(app.buttons["anchor-symbol"].firstMatch)
        tap(app.buttons["symbol-sun.max"])
        tap(app.buttons["Planer"].firstMatch)

        save()
        tap(app.buttons["update-Ruhiger Tag"])
        XCTAssertTrue(app.buttons["Ersetzen und Entwurf verwerfen"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "library-update-with-draft")
        app.alerts.buttons["Abbrechen"].firstMatch.tap()
        tap(app.buttons["template-cancel"])
        tap(app.buttons["Bibliothek"].firstMatch)
        XCTAssertTrue(app.buttons["anchor-symbol"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["anchor-symbol"].firstMatch.value as? String, "Sonne")

        // Without a draft; from a finished day.
        tap(app.buttons["Planer"].firstMatch)
        tap(app.buttons["plan-mode"])
        tap(app.buttons["more"])
        tap(app.buttons["Als Vorlage speichern"].firstMatch)
        tap(app.buttons["update-Projekttag"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.firstMatch.label.contains("Projekttag"))
        tap(app.buttons["Vorlage ersetzen"].firstMatch)
        XCTAssertTrue(app.buttons["update-Projekttag"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit plan"].exists)
    }

    /// The keyboard has to let go before the field disappears, whichever way the page is left.
    @MainActor
    func testLeavingTheEditorWhileTyping() {
        let app = launch("filled")
        open(app, "templates")
        tap(app.buttons["entry-Lerntag"])
        tap(app.buttons["template-mode"])
        XCTAssertTrue(app.buttons["back-to-templates"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        var name = "Frühstück"
        for round in 0..<6 {
            tapName(app, name)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
            app.typeText("x")
            name += "x"
            switch round % 3 {
            case 0:
                tap(app.buttons["Planer"].firstMatch)
                XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 5))
                tap(app.buttons["Bibliothek"].firstMatch)
            case 1:
                tap(app.buttons["section-workspaces"])
                tap(app.buttons["section-templates"])
            default:
                tap(app.buttons["template-mode"])
                XCTAssertTrue(app.buttons["entry-Lerntag"].waitForExistence(timeout: 5))
                tap(app.buttons["template-mode"])
            }
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5), "Round \(round)")
            Thread.sleep(forTimeInterval: 1)
        }
    }

    // MARK: Kept on the device

    @MainActor
    func testLibrarySurvivesARestart() {
        var app = launch("stored", extra: ["-resetPlans", "YES"])
        open(app, "activities")
        tap(app.buttons["add-sport"])
        type(app, "Klettern")
        tap(app.buttons["name-save"])
        XCTAssertTrue(app.buttons["activity-Klettern"].waitForExistence(timeout: 5))
        swipeToArchive(app, app.buttons["activity-Lesen"])
        open(app, "templates")
        tap(app.buttons["entry-Projekttag"])
        tap(app.buttons["template-mode"])
        tap(app.buttons["anchor-symbol"].firstMatch)
        tap(app.buttons["symbol-house"])
        app.terminate()

        app = launch("stored")
        open(app, "activities")
        XCTAssertTrue(app.buttons["activity-Klettern"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["activity-Lesen"].exists)
        // The unsaved draft is still open.
        tap(app.buttons["section-templates"])
        XCTAssertTrue(app.buttons["back-to-templates"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["anchor-symbol"].firstMatch.value as? String, "Haus")
    }

    // MARK: Helpers

    /// By label only: a plain lookup would also find the button whose current value it is.
    @MainActor
    private func offers(_ app: XCUIApplication, _ option: String) -> Bool {
        app.buttons.matching(NSPredicate(format: "label == %@", option)).firstMatch.exists
    }

    @MainActor
    private func open(_ app: XCUIApplication, _ section: String) {
        tap(app.buttons["Bibliothek"].firstMatch)
        tap(app.buttons["section-\(section)"])
        Thread.sleep(forTimeInterval: 0.5)
    }

    @MainActor
    private func title(_ app: XCUIApplication) -> String {
        Thread.sleep(forTimeInterval: 0.5)
        return app.staticTexts["page-title"].firstMatch.label
    }

    @MainActor
    private func type(_ app: XCUIApplication, _ text: String) {
        let field = app.textFields["name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        field.typeText(text)
    }

    @MainActor
    private func clear(_ app: XCUIApplication) {
        let field = app.textFields["name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        // At the end of the text, wherever the cursor started.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let count = (field.value as? String)?.count ?? 0
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count))
    }

    @MainActor
    private func swipeToArchive(_ app: XCUIApplication, _ row: XCUIElement) {
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        tap(app.buttons["Archivieren"].firstMatch)
    }
}

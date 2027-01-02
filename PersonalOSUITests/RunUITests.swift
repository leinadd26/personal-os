import XCTest

/// The day on the iPhone. Every test needs an iPhone simulator.
final class RunUITests: XCTestCase {
    /// The whole example day, turned again and again. Turning never takes a step.
    @MainActor
    func testTheExampleFromStartToEnd() {
        let app = launchPhone("empty")
        tap(app.buttons["try-example"])
        XCTAssertTrue(app.buttons["example-menu"].waitForExistence(timeout: 5))

        // Ready
        XCTAssertEqual(runAction(app), "Block starten")
        turn(.landscapeLeft)
        XCTAssertEqual(runTime(app), "25")
        advance(app, "Block starten", then: "Block beenden")
        turn(.portrait)
        XCTAssertEqual(runAction(app), "Block beenden")
        XCTAssertEqual(elements(app, "run-position").firstMatch.label, "Block 1 von 4")
        XCTAssertFalse(app.buttons["run-resume"].exists, "Productive blocks have no interruption")
        turn(.landscapeRight)

        // Pause, ended without starting the next block
        advance(app, "Block beenden", then: "Pause beenden")
        turn(.portrait)
        XCTAssertEqual(elements(app, "run-name").firstMatch.label, "Pause")
        advance(app, "Pause beenden", then: "Block starten")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(runAction(app), "Block starten")
        XCTAssertEqual(elements(app, "run-name").firstMatch.label, "Programmieren")

        // Across the anchor without a pause
        advance(app, "Block starten", then: "Block beenden")
        advance(app, "Block beenden", then: "Block starten")
        XCTAssertEqual(elements(app, "run-name").firstMatch.label, "Krafttraining")

        // Sport: stop, turn, go on, stop, end
        advance(app, "Block starten", then: "Zeit stoppen")
        Thread.sleep(forTimeInterval: 3)
        advance(app, "Zeit stoppen", then: "Sport beenden")
        let stopped = runTime(app)
        XCTAssertTrue(stopped.hasPrefix("00:0") && stopped != "00:00", stopped)
        turn(.landscapeLeft)
        XCTAssertEqual(runTime(app), stopped)
        XCTAssertEqual(runAction(app), "Sport beenden")
        tap(app.buttons["run-resume"])
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(runAction(app), "Zeit stoppen")
        advance(app, "Zeit stoppen", then: "Sport beenden")
        XCTAssertGreaterThan(runTime(app), stopped)
        turn(.portrait)
        advance(app, "Sport beenden", then: "Pause beenden")
        advance(app, "Pause beenden", then: "Block starten")
        advance(app, "Block starten", then: "Block beenden")
        turn(.landscapeRight)
        advance(app, "Block beenden", then: nil)
        XCTAssertFalse(app.buttons["run-action"].exists)
        turn(.portrait)
        XCTAssertEqual(elements(app, "run-name").firstMatch.label, "Tag abgeschlossen")

        // Repeats only on request
        tap(app.buttons["run-repeat"])
        XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 5))
        XCTAssertEqual(elements(app, "run-position").firstMatch.label, "Block 1 von 4")
        tap(app.buttons["example-menu"])
        tap(app.buttons["Beispieltag schließen"].firstMatch)
        XCTAssertTrue(app.buttons["try-example"].waitForExistence(timeout: 5))
    }

    /// Quick taps end the block, but not the pause that takes its place.
    @MainActor
    func testQuickTapsTakeOneStep() {
        let app = launchPhone("overview")
        advance(app, "Block starten", then: "Block beenden")
        app.buttons["run-action"].firstMatch.tap(withNumberOfTaps: 4, numberOfTouches: 1)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(runAction(app), "Pause beenden")
    }

    /// Quit, restarted, run over, past the full hour and past midnight.
    @MainActor
    func testTimeSurvivesARestart() {
        func reopen(_ now: String) -> XCUIApplication {
            XCUIApplication().terminate()
            return launchPhone("stored", now: now, reset: false)
        }
        var app = launchPhone("stored", now: "2026-12-26T09:00:00")
        tap(app.buttons["try-example"])
        advance(app, "Block starten", then: "Block beenden")

        // In the background the time goes on.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        XCTAssertEqual(runAction(app), "Block beenden")

        app = reopen("2026-12-26T09:40:20")
        XCTAssertEqual(runTime(app), "+15")
        capture(app, "iphone-over-portrait-dark")
        turn(.landscapeLeft)
        XCTAssertEqual(runTime(app), "+15")
        capture(app, "iphone-over-landscape-dark")
        turn(.portrait)
        advance(app, "Block beenden", then: "Pause beenden")
        app = reopen("2026-12-26T09:45:00")
        XCTAssertTrue(runTime(app).hasPrefix("+"), runTime(app))
        advance(app, "Pause beenden", then: "Block starten")
        advance(app, "Block starten", then: "Block beenden")
        advance(app, "Block beenden", then: "Block starten")

        // Sport over the full hour, seen live
        app = reopen("2026-12-26T22:55:00")
        advance(app, "Block starten", then: "Zeit stoppen")
        app = reopen("2026-12-26T23:54:50")
        XCTAssertTrue(runTime(app).hasPrefix("59:"), runTime(app))
        turn(.landscapeLeft)
        let hour = NSPredicate(format: "value BEGINSWITH '1:00:'")
        expectation(for: hour, evaluatedWith: elements(app, "run-time").firstMatch)
        waitForExpectations(timeout: 25)
        capture(app, "iphone-hour-landscape-dark")
        turn(.portrait)
        capture(app, "iphone-hour-portrait-dark")

        // Past midnight the block stays with its day.
        app = reopen("2026-12-26T23:59:52")
        let yesterday = NSPredicate(format: "label == 'Gestern'")
        expectation(for: yesterday, evaluatedWith: elements(app, "run-title").firstMatch)
        waitForExpectations(timeout: 25)
        XCTAssertEqual(runAction(app), "Zeit stoppen")
        app = reopen("2026-12-27T00:20:00")
        XCTAssertEqual(elements(app, "run-title").firstMatch.label, "Gestern")
        XCTAssertTrue(runTime(app).hasPrefix("1:25:") || runTime(app).hasPrefix("1:24:"), runTime(app))
    }

    /// Many blocks, long names and missing values. Scrolling is left alone, the way back is one tap.
    @MainActor
    func testALongDayScrolls() {
        let app = launchPhone("long")
        advance(app, "Block starten", then: "Block beenden")
        XCTAssertEqual(elements(app, "run-position").firstMatch.label, "Block 1 von 10")
        capture(app, "iphone-long-portrait-dark")
        app.swipeUp()
        XCTAssertTrue(app.buttons["run-return"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(app.buttons["run-return"].exists, "The page must not jump back by itself")
        app.swipeUp()
        capture(app, "iphone-long-end-portrait-dark")
        tap(app.buttons["run-return"])
        XCTAssertTrue(elements(app, "run-position").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["run-action"].isHittable)

        // Without an activity the kind is shown.
        advance(app, "Block beenden", then: "Pause beenden")
        advance(app, "Pause beenden", then: "Block starten")
        XCTAssertEqual(elements(app, "run-name").firstMatch.label, "Sport")
        turn(.landscapeLeft)
        XCTAssertFalse(app.buttons["run-workspace"].exists)
        turn(.portrait)

        // Earlier blocks are above.
        app.swipeDown()
        XCTAssertTrue(elements(app, "past-block").firstMatch.waitForExistence(timeout: 5))
        capture(app, "iphone-history-portrait-dark")
    }

    /// Every step leaves the card at the top, however much was added above it.
    @MainActor
    func testEveryStepKeepsTheCardAtTheTop() {
        let app = launchPhone("empty")
        tap(app.buttons["try-example"])
        XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let card = elements(app, "run-card").firstMatch
        let top = card.frame.minY
        for next in ["Block beenden", "Pause beenden", "Block starten", "Block beenden", "Block starten", "Zeit stoppen", "Sport beenden", "Pause beenden", "Block starten", "Block beenden"] {
            advance(app, runAction(app), then: next)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertEqual(card.frame.minY, top, accuracy: 1, "Before \(next)")
        }
        advance(app, "Block beenden", then: nil)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(card.frame.minY, top, accuracy: 1, "At the end of the day")

        // Also from further up, and after turning
        app.swipeDown()
        turn(.landscapeLeft)
        turn(.portrait)
        XCTAssertEqual(card.frame.minY, top, accuracy: 1, "After turning")
    }

    /// The anchor before the waiting block is on the card, after the start it is in the past.
    @MainActor
    func testAnAnchorIsShownOnce() {
        let app = launchPhone("empty")
        func check(_ name: String, inTimeline count: Int, line: UInt = #line) {
            let rows = elements(app, "run-anchor").matching(NSPredicate(format: "label CONTAINS %@", name))
            XCTAssertEqual(rows.count, count, "\(name) in the timeline", line: line)
            let onCard = elements(app, "run-card").firstMatch.staticTexts.matching(NSPredicate(format: "label == %@", name))
            XCTAssertEqual(onCard.count, 1 - count, "\(name) on the card", line: line)
        }
        tap(app.buttons["try-example"])
        XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 5))
        check("Frühstück", inTimeline: 0)
        app.swipeDown()
        capture(app, "iphone-first-anchor-portrait-dark")
        XCTAssertTrue(elements(app, "run-position").firstMatch.exists)
        XCTAssertFalse(app.buttons["run-return"].exists, "Pulling the page is no reason for a way back")
        advance(app, "Block starten", then: "Block beenden")
        check("Frühstück", inTimeline: 1)
        app.swipeDown()
        capture(app, "iphone-first-past-portrait-dark")
        XCTAssertFalse(app.buttons["run-return"].exists, "The card is still in sight")

        advance(app, "Block beenden", then: "Pause beenden")
        advance(app, "Pause beenden", then: "Block starten")
        advance(app, "Block starten", then: "Block beenden")
        advance(app, "Block beenden", then: "Block starten")
        check("Mittagessen", inTimeline: 0)
        check("Frühstück", inTimeline: 1)
        app.swipeDown()
        capture(app, "iphone-second-anchor-portrait-dark")
        advance(app, "Block starten", then: "Zeit stoppen")
        check("Mittagessen", inTimeline: 1)
    }

    /// Few remaining entries don't spread over the page, also with large text.
    @MainActor
    func testTheTimelineStaysCompact() {
        for (name, textSize) in [("standard", nil), ("large", "UICTContentSizeCategoryAccessibilityL")] as [(String, String?)] {
            let app = launchPhone("empty", textSize: textSize)
            tap(app.buttons["try-example"])
            XCTAssertTrue(app.buttons["run-action"].waitForExistence(timeout: 5))
            capture(app, "iphone-compact-\(name)-start-portrait-dark")
            advance(app, "Block starten", then: "Block beenden")
            let usual = elements(app, "next-pause").firstMatch.frame.height
            advance(app, "Block beenden", then: "Pause beenden")
            advance(app, "Pause beenden", then: "Block starten")
            advance(app, "Block starten", then: "Block beenden")
            advance(app, "Block beenden", then: "Block starten")
            advance(app, "Block starten", then: "Zeit stoppen")
            Thread.sleep(forTimeInterval: 1)
            let pause = elements(app, "next-pause").firstMatch.frame
            let block = elements(app, "next-block").firstMatch.frame
            XCTAssertEqual(pause.height, usual, accuracy: 1, name)
            XCTAssertLessThan(pause.height, textSize == nil ? 40 : 80, name)
            // iOS 27 measures up to the symbol instead of the whole row.
            XCTAssertLessThan(block.minY - pause.maxY, 9, name)
            capture(app, "iphone-compact-\(name)-portrait-dark")
        }
    }

    @MainActor
    func testScreenshotsLight() { screenshots("light") }

    @MainActor
    func testScreenshotsDark() { screenshots("dark") }

    @MainActor
    private func screenshots(_ look: String) {
        let app = launchPhone("empty", appearance: look, extra: ["-pc", "ready"])
        func both(_ name: String) {
            capture(app, "iphone-\(name)-portrait-\(look)")
            turn(.landscapeLeft)
            capture(app, "iphone-\(name)-landscape-\(look)")
            if name == "active" {
                tap(app.buttons["run-workspace"])
                XCTAssertTrue(elements(app, "pc-card").firstMatch.waitForExistence(timeout: 5))
                capture(app, "iphone-workspace-landscape-\(look)")
                // The empty strip beside the page, but below the island, where touches belong to the system.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.84)).tap()
                XCTAssertTrue(elements(app, "pc-card").firstMatch.waitForNonExistence(timeout: 5))
            }
            turn(.portrait)
        }
        both("empty")
        tap(app.buttons["try-example"])
        both("ready")
        advance(app, "Block starten", then: "Block beenden")
        both("active")
        advance(app, "Block beenden", then: "Pause beenden")
        both("pause")
        advance(app, "Pause beenden", then: "Block starten")
        advance(app, "Block starten", then: "Block beenden")
        advance(app, "Block beenden", then: "Block starten")
        both("sport-ready")
        advance(app, "Block starten", then: "Zeit stoppen")
        both("sport")
        advance(app, "Zeit stoppen", then: "Sport beenden")
        both("stopped")
        advance(app, "Sport beenden", then: "Pause beenden")
        advance(app, "Pause beenden", then: "Block starten")
        advance(app, "Block starten", then: "Block beenden")
        advance(app, "Block beenden", then: nil)
        both("finished")
    }
}

/// Plays the day while motion.yml records the iPhone.
final class RunMotionTests: XCTestCase {
    @MainActor
    func testWholeDay() {
        let app = launchPhone("empty")
        let act = { self.tap(app.buttons["run-action"].firstMatch) }
        step("open-example") { tap(app.buttons["try-example"]) }
        step("pull-down") { pull(app, by: 160) }
        step("start") { act() }
        step("look-back") { pull(app, by: 90) }
        step("turn-left", settle: 2) { XCUIDevice.shared.orientation = .landscapeLeft }
        step("turn-back", settle: 2) { XCUIDevice.shared.orientation = .portrait }
        step("finish-block") { act() }
        step("end-pause") { act() }
        step("start-second") { act() }
        step("finish-second") { act() }
        step("start-sport", settle: 3) { act() }
        step("stop-sport") { act() }
        step("resume-sport", settle: 3) { tap(app.buttons["run-resume"]) }
        step("quick-stop", settle: 0.1) { act() }
        step("quick-resume", settle: 0.1) { tap(app.buttons["run-resume"]) }
        step("stop-again") { act() }
        step("turn-stopped", settle: 2) { XCUIDevice.shared.orientation = .landscapeRight }
        step("finish-sport") { act() }
        step("end-pause-sideways") { act() }
        step("start-sideways") { act() }
        step("finish-day") { act() }
        step("turn-finished", settle: 2) { XCUIDevice.shared.orientation = .portrait }
        step("scroll-up") { app.swipeDown() }
    }

    /// Scrolling on a day that is longer than the screen.
    @MainActor
    func testLongDay() {
        let app = launchPhone("long")
        step("start") { tap(app.buttons["run-action"].firstMatch) }
        step("nudge") { pull(app, by: -60) }
        step("nudge-back") { pull(app, by: 90) }
        step("scroll-away") { app.swipeUp() }
        step("return") { tap(app.buttons["run-return"]) }
        step("finish") { tap(app.buttons["run-action"].firstMatch) }
        step("end-pause-sideways", settle: 2) {
            XCUIDevice.shared.orientation = .landscapeLeft
            Thread.sleep(forTimeInterval: 2)
            tap(app.buttons["run-action"].firstMatch)
        }
    }

    /// Slowly by finger, let go without momentum.
    @MainActor
    private func pull(_ app: XCUIApplication, by dy: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: 250, thenHoldForDuration: 0.4)
    }
}

import XCTest

/// The first start with the server in memory. Real credentials never appear in a test.
class OnboardingTestCase: XCTestCase {
    @MainActor
    func start(orientation: UIDeviceOrientation, textSize: String? = nil, extra: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "empty", "-onboarding", "YES", "-appearance", "dark"]
            + (textSize.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? []) + extra
        app.launch()
        XCTAssertTrue(app.buttons["onboarding-action"].waitForExistence(timeout: 30))
        return app
    }

    @MainActor
    func expectTitle(_ app: XCUIApplication, _ text: String, line: UInt = #line) {
        let title = elements(app, "onboarding-title").matching(NSPredicate(format: "label == %@", text)).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 25), "Missing: \(text)", line: line)
    }

    /// Lets the scene come to rest first.
    @MainActor
    func picture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 2.5)
        capture(app, "onboarding-\(name)")
    }

    /// From the welcome to the end, with a wrong password on the way.
    @MainActor
    func goThrough(_ app: XCUIApplication, _ name: String) {
        expectTitle(app, "Willkommen.")
        picture(app, "\(name)-1")
        tap(app.buttons["onboarding-action"])
        expectTitle(app, "Anmelden")
        XCTAssertFalse(app.buttons["onboarding-action"].isEnabled)
        picture(app, "\(name)-2")
        let email = app.textFields["onboarding-email"]
        tap(email)
        email.typeText("test@example.com\n")
        let password = app.secureTextFields["onboarding-password"]
        password.typeText("falsch")
        picture(app, "\(name)-3-keyboard")
        password.typeText("\n")
        XCTAssertTrue(elements(app, "onboarding-problem").firstMatch.waitForExistence(timeout: 10))
        picture(app, "\(name)-4-problem")
        tap(password)
        password.typeText("test")
        tap(app.buttons["onboarding-action"])
        expectTitle(app, "Verbunden.")
        picture(app, "\(name)-5")
    }
}

final class PhoneOnboardingUITests: OnboardingTestCase {
    @MainActor
    func testFirstStart() {
        let app = start(orientation: .portrait)
        goThrough(app, "iphone-portrait-")
        XCTAssertTrue(elements(app, "onboarding-text").firstMatch.label.contains("iPad"))
        tap(app.buttons["onboarding-action"])
        XCTAssertTrue(app.buttons["try-example"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["onboarding-action"].exists)
    }

    @MainActor
    func testOnItsSide() {
        let app = start(orientation: .landscapeLeft)
        goThrough(app, "iphone-landscape")
        turn(.portrait)
        picture(app, "iphone-portrait-turned")
    }

    @MainActor
    func testLargeType() {
        let app = start(orientation: .portrait, textSize: "UICTContentSizeCategoryAccessibilityXXXL")
        goThrough(app, "iphone-portrait-xxxl")
    }

    @MainActor
    func testWithoutAnAccount() {
        let app = start(orientation: .portrait)
        tap(app.buttons["onboarding-action"])
        tap(app.buttons["onboarding-later"])
        XCTAssertTrue(app.buttons["try-example"].waitForExistence(timeout: 10))
    }

    /// The preview leaves the day that is under way exactly as it was.
    @MainActor
    func testPreview() {
        let app = launchPhone("overview", extra: ["-sync", "connected"])
        advance(app, "Block starten", then: "Block beenden")
        tap(app.buttons["settings"])
        let preview = app.buttons["preview-onboarding"]
        if !preview.waitForExistence(timeout: 5) || !preview.isHittable { app.swipeUp() }
        capture(app, "onboarding-iphone-portrait-settings")
        tap(preview)
        expectTitle(app, "Willkommen.")
        tap(app.buttons["onboarding-replay"])
        expectTitle(app, "Willkommen.")
        picture(app, "iphone-portrait-preview-1")
        tap(app.buttons["onboarding-action"])
        Thread.sleep(forTimeInterval: 4)
        picture(app, "iphone-portrait-preview-2")
        tap(app.buttons["onboarding-action"])
        expectTitle(app, "Verbunden.")
        picture(app, "iphone-portrait-preview-3")
        tap(app.buttons["onboarding-action"])
        XCTAssertTrue(app.buttons["onboarding-action"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(runAction(app), "Block beenden")
    }
}

final class PadOnboardingUITests: OnboardingTestCase {
    @MainActor
    func testFirstStart() {
        let app = start(orientation: .landscapeLeft)
        goThrough(app, "ipad-landscape")
        turn(.portrait)
        picture(app, "ipad-portrait-turned")
        turn(.landscapeLeft)
        tap(app.buttons["onboarding-action"])
        XCTAssertTrue(app.buttons["plan-mode"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testUpright() {
        let app = start(orientation: .portrait)
        goThrough(app, "ipad-portrait-")
    }

    @MainActor
    func testPreview() {
        let app = launch("overview", extra: ["-sync", "connected"])
        tap(app.buttons["settings"])
        let preview = app.buttons["preview-onboarding"]
        if !preview.waitForExistence(timeout: 5) || !preview.isHittable { app.swipeUp() }
        capture(app, "onboarding-ipad-landscape-settings")
        tap(preview)
        expectTitle(app, "Willkommen.")
        tap(app.buttons["onboarding-close"])
        XCTAssertTrue(app.buttons["onboarding-close"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["plan-mode"].exists)
    }
}

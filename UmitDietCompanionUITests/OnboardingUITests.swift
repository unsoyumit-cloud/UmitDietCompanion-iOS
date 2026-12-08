import XCTest

final class OnboardingUITests: XCTestCase {
    @MainActor
    func testFreshInstallCanFinishSetupWithoutHealthConnections() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let offline = app.buttons["Continue on this device"]
        XCTAssertTrue(offline.waitForExistence(timeout: 15))
        offline.tap()

        XCTAssertTrue(app.navigationBars["Set Up Zindivo"].waitForExistence(timeout: 10))
        app.textFields["onboarding.name"].tap()
        app.textFields["onboarding.name"].typeText("New Test User")
        app.buttons["onboarding.birthDate"].tap()
        app.buttons["Use This Date"].tap()
        app.buttons["onboarding.gender"].tap()
        app.buttons["Female"].tap()

        for (field, value) in [("Height", "168"), ("Current weight", "85"), ("Target weight", "75")] {
            let input = app.textFields["onboarding.\(field)"]
            if !input.isHittable { app.swipeUp() }
            input.tap()
            input.typeText(value)
        }
        app.toolbars.buttons["Done"].tap()
        app.swipeUp()
        app.buttons["onboarding.activity"].tap()
        app.buttons["Lightly Active"].tap()
        app.buttons["onboarding.eatingStyle"].tap()
        app.buttons["Intermittent Fasting"].tap()
        app.buttons["onboarding.continue"].tap()

        XCTAssertTrue(app.staticTexts["Choose your starting goals"].waitForExistence(timeout: 5))
        app.swipeUp()
        app.buttons["onboarding.continue"].tap()
        XCTAssertTrue(app.navigationBars["Health Connections"].waitForExistence(timeout: 10))
        app.swipeUp()
        app.buttons["Start Using Zindivo"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "New Test User")).firstMatch.waitForExistence(timeout: 15))

        app.terminate()
        app.launch()
        XCTAssertFalse(app.navigationBars["Set Up Zindivo"].exists)
        XCTAssertFalse(app.navigationBars["Health Connections"].exists)
    }
}

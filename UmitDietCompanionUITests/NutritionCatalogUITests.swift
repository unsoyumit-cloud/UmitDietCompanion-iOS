import XCTest

final class NutritionCatalogUITests: XCTestCase {
    @MainActor
    func testSearchQueryTransfersToAIOnFirstPresentationAndReopen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--nutrition-preview"]
        app.launch()
        let add = app.buttons["Add food"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Karidesli salata")
        let analyze = app.buttons["foodSearchAnalyzeWithAI"]
        if !analyze.isHittable { app.swipeUp() }
        XCTAssertTrue(analyze.waitForExistence(timeout: 5))
        analyze.tap()
        let input = app.textFields["aiMealDescription"].firstMatch
        let multiline = app.textViews["aiMealDescription"].firstMatch
        let field = input.waitForExistence(timeout: 5) ? input : multiline
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Karidesli salata")
        XCTAssertFalse(app.buttons["Send to AI"].isEnabled)
        app.buttons["Close"].tap()
        analyze.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Karidesli salata")
        // Do not send a paid AI request in UI verification.
    }

    @MainActor
    func testOfflineMealSelectionAndBreakfastLayout() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let nutrition = app.staticTexts["Nutrition"].firstMatch
        XCTAssertTrue(nutrition.waitForExistence(timeout: 15))
        nutrition.tap()
        let addButton = app.buttons["Add Today's Meal"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 8))
        addButton.tap()
        XCTAssertTrue(app.navigationBars["Add Meal"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Save Meal"].isEnabled)
        app.buttons["Breakfast"].tap()
        XCTAssertTrue(app.staticTexts["Eggs & hot dishes"].exists)
        XCTAssertTrue(app.staticTexts["Cheese & dairy"].exists)
        app.buttons["Lunch"].tap()
        app.buttons["Select a food (optional)"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Food Library"].waitForExistence(timeout: 5))
        let soup = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mercimek çorbası")).firstMatch
        XCTAssertTrue(soup.waitForExistence(timeout: 5))
        soup.tap()
        XCTAssertTrue(app.buttons["Save Meal"].isEnabled)
        XCTAssertTrue(app.staticTexts["171 kcal · 9 g protein"].exists)
        app.buttons["Add food"].tap()
        XCTAssertTrue(app.navigationBars["Food Library"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("hiyar")
        let cucumber = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Salatalık")).firstMatch
        XCTAssertTrue(cucumber.waitForExistence(timeout: 5))
        cucumber.tap()
        XCTAssertTrue(app.staticTexts["Vegetables & fruit"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Nutrition catalog entry"
        shot.lifetime = .keepAlways
        add(shot)
    }
}


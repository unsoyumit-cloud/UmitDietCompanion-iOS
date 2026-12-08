import XCTest
@testable import UmitDietCompanion

final class AIMealPortionTests: XCTestCase {
    func testExplicitTurkishAndEnglishPortions() {
        let leading = AIMealPortion.parse("200 g mercimek çorbası")
        XCTAssertEqual(leading?.food, "mercimek çorbası")
        XCTAssertEqual(leading?.quantity, "200")
        XCTAssertEqual(leading?.unit, .grams)
        let trailing = AIMealPortion.parse("California sushi 6 adet")
        XCTAssertEqual(trailing?.food, "California sushi")
        XCTAssertEqual(trailing?.unit, .pieces)
        XCTAssertEqual(AIMealPortion.parse("1,5 kase çorba")?.unit, .bowls)
        XCTAssertNil(AIMealPortion.parse("200 g soup and 2 pieces bread"))
        XCTAssertNil(AIMealPortion.parse("California sushi"))
    }
    func testMissingOrInvalidPortionCannotGenerateRequest() {
        for value in ["", "0", "-1", "nan", "inf", "10001"] {
            XCTAssertNil(AIMealPortion.prompt(food: "Sushi", quantity: value, unit: .pieces))
        }
        XCTAssertNil(AIMealPortion.prompt(food: " ", quantity: "6", unit: .pieces))
        XCTAssertTrue(AIMealPortion.prompt(food: "California sushi", quantity: "6", unit: .pieces)!.contains("6 pieces of California sushi"))
        XCTAssertTrue(AIMealPortion.prompt(food: "Soup", quantity: "1,5", unit: .bowls)!.contains("1.5 bowls"))
    }
}

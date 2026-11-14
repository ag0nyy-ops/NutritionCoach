import XCTest

/// A food with a household serving: the amount typed in the search is applied, the stepper moves in servings, and the unit picker offers the household unit, grams and ounces.
final class ServingTests: AppTestCase {
    func testTypedAmountStepperAndUnitPicker() {
        launch(["-seedDemoFood", "YES", "-startTab", "food", "-openAddFood", "YES", "-openSheet", "detailServing"], tabBar: false)
        let field = app.textFields.firstMatch
        wait(field, 15)
        XCTAssertEqual(field.value as? String, "2", "“2 eggs” opens at 2 of the egg serving")
        XCTAssertTrue(app.staticTexts["143"].exists, "2 eggs of 50 g at 143 kcal per 100 g")
        XCTAssertTrue(any("Amount, eggs").exists)
        func step(_ d: String) { app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", d)).firstMatch.tap() }
        step("Increment")
        XCTAssertEqual(field.value as? String, "2.5", "above one serving the step is a half")
        for _ in 0..<4 { step("Decrement") }
        XCTAssertEqual(field.value as? String, "0.75", "at or below one serving the step is a quarter")
        step("Increment")                                           // back to 1 egg = 50 g
        // the unit picker: household servings, then grams and ounces; switching to grams keeps the same weight
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unit'")).firstMatch.tap()
        XCTAssertTrue(wait(app.buttons["1 cup (245 g)"], 5).exists, "the source's other portion is offered")
        XCTAssertTrue(app.buttons["Ounces"].exists)
        app.buttons["Grams"].tap()
        XCTAssertEqual(field.value as? String, "50")
        XCTAssertTrue(app.staticTexts["72"].exists, "50 g is still 72 kcal: the unit never changes the nutrition")
        shot("serving-detail")
    }
}

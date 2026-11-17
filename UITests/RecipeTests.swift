import XCTest

/// Building a recipe: an ingredient's weight is typed in a sheet (decimal pad), never an alert.
final class RecipeTests: AppTestCase {
    func testIngredientWeightIsTypedInASheetAndCanBeEdited() {
        launch(["-startTab", "food", "-openAddFood", "YES"])
        wait(app.buttons["Create"]).tap()
        wait(app.buttons["New Recipe"]).tap()
        wait(app.buttons["Add Ingredient"], 8).tap()
        let search = wait(app.searchFields["Chicken breast, rice, olive oil"], 8)      // the picker's own field, not the Add Food one behind it
        search.tap(); search.typeText("chicken breast raw")
        wait(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'chicken'")).firstMatch, 20).tap()
        wait(app.navigationBars["Ingredient Weight"], 8)
        XCTAssertEqual(app.alerts.count, 0, "the weight is not asked for in an alert")
        let field = wait(app.textFields["ingredient-grams"], 5)
        field.typeText("200")
        app.navigationBars["Ingredient Weight"].buttons["Add"].tap()
        XCTAssertTrue(wait(any("200 g"), 8, "the ingredient is listed with its weight").exists)
        // tapping the row edits it in the same kind of sheet, filled with the current weight
        app.buttons.matching(NSPredicate(format: "label CONTAINS '200 g'")).firstMatch.tap()
        wait(app.navigationBars["Edit Weight"], 8)
        XCTAssertEqual(wait(app.textFields["ingredient-grams"], 5).value as? String, "200")
        app.navigationBars["Edit Weight"].buttons["Cancel"].tap()
        XCTAssertTrue(wait(any("200 g"), 5).exists, "cancelling keeps the weight")
        shot("recipe-ingredient")
    }
}

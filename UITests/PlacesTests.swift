import XCTest

/// Logging a restaurant item with no barcode: chain, menu category, item; an item with no published weight is counted per item; an unlisted item can be added as your own.
final class PlacesTests: AppTestCase {
    private func openPlaces() {
        launch(["-seedDemoFood", "YES", "-startTab", "food", "-openAddFood", "YES", "-openSheet", "places"], tabBar: false)
        wait(app.navigationBars["Places"], 30)
    }

    func testChainCategoryItemAndPerItemServing() {
        openPlaces()
        let field = app.searchFields["Restaurant"]
        field.tap(); field.typeText("mcdon")
        wait(app.buttons["McDonald's"], 20).tap()
        wait(app.navigationBars["McDonald's"], 8)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Burgers'")).firstMatch.tap()
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Quarter Pounder w/ Cheese' AND label CONTAINS '530 kcal'")).firstMatch
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Big Mac'")).firstMatch, 10)
        for _ in 0..<6 where !item.exists { app.swipeUp() }
        wait(item, 5)
        XCTAssertTrue(item.label.contains("1 burger"), item.label)
        item.tap()
        XCTAssertTrue(wait(app.staticTexts["530"], 10).exists, "one Quarter Pounder with Cheese is 530 kcal")
        XCTAssertTrue(any("McDonald's · 1 burger").exists)
        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "Increment")).firstMatch.tap()
        XCTAssertTrue(wait(app.staticTexts["795"], 5).exists, "1.5 burgers")
        // no weight was published, so grams and ounces are not offered
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Unit'")).firstMatch.tap()
        XCTAssertTrue(wait(app.buttons["1 burger"], 5).exists)
        XCTAssertFalse(app.buttons["Grams"].exists); XCTAssertFalse(app.buttons["Ounces"].exists)
        shot("places-item")
    }

    func testSizesAreTogetherAndACustomItemIsSavedUnderItsPlace() {
        openPlaces()
        let field = app.searchFields["Restaurant"]
        field.tap(); field.typeText("mcdon")
        wait(app.buttons["McDonald's"], 20).tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fried Potatoes'")).firstMatch.tap()
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'French Fries'")).firstMatch, 10).tap()      // one row; its sizes open under it
        for size in ["Small", "Medium", "Large"] { XCTAssertTrue(wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", size)).firstMatch, 5).exists, size) }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Medium' AND label CONTAINS '340 kcal'")).firstMatch.exists)
        app.navigationBars.buttons.firstMatch.tap()
        // an item that isn't on the list
        wait(app.buttons["Add a Custom Item"], 8).tap()
        wait(app.navigationBars["New Menu Item"], 8)
        let name = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Item'")).firstMatch
        name.tap(); name.typeText("Test McWrap")
        XCTAssertEqual(app.textFields.matching(NSPredicate(format: "placeholderValue == 'Restaurant'")).firstMatch.value as? String, "McDonald's", "the place is filled in")
        let kcal = app.cells.containing(.staticText, identifier: "Calories").textFields.firstMatch
        kcal.tap(); kcal.typeText("410")
        XCTAssertEqual(kcal.value as? String, "410")
        app.navigationBars["New Menu Item"].buttons["Save"].tap()
        let mine = wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Test McWrap' AND label CONTAINS '410 kcal'")).firstMatch, 10, "the custom item is listed under My Items for this place")
        XCTAssertTrue(mine.label.contains("1 item"), mine.label)
        shot("places-custom-item")
    }
}

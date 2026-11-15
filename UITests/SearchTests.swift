import XCTest

/// Food search from the on-device index: grouped results, typo tolerance, a typed amount applied to the row, a chain-led query.
final class SearchTests: AppTestCase {
    func testTypoAndAmountFindTheFoodFromTheBundledIndex() {
        launch(["-seedDemoFood", "YES", "-startTab", "food", "-openAddFood", "YES", "-searchQuery", "2 egs"], tabBar: false)
        // "egs" is corrected to "egg"; the amount in front is applied to the egg's own serving
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Egg, whole' AND label CONTAINS '2 eggs (100 g)'")).firstMatch
        wait(row, 30, "an egg row with “2 eggs (100 g)” should appear from the bundled index")
        XCTAssertTrue(app.staticTexts["Foods"].exists, "results are grouped")
        shot("search-typo-amount")
    }

    func testChainLedQueryLeadsWithThatChainsItems() {
        launch(["-seedDemoFood", "YES", "-startTab", "food", "-openAddFood", "YES", "-searchQuery", "mcdonalds big mac"], tabBar: false)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Big Mac' AND label CONTAINS \"McDonald's\"")).firstMatch
        wait(row, 30)
        XCTAssertTrue(app.staticTexts["Restaurants"].exists)
        shot("search-chain")
    }
}

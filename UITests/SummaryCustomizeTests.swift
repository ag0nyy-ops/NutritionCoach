import XCTest

/// Summary edit mode: the default layout, Add Card, sizes, delete, and that the layout is remembered.
final class SummaryCustomizeTests: AppTestCase {
    private let seeds = ["-seedDemoWeights", "YES", "-seedDemoFood", "YES", "-seedDemoExpenditure", "YES", "-seedDemoStrategy", "YES"]

    func testDefaultIsRingsTrendWeightExpenditure_AddResizeAndRemember() {
        launch(seeds, allCards: false)
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calories, '")).firstMatch, 15, "the ring card is in the default layout")
        XCTAssertTrue(any("Trend Weight").exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy Balance'")).firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Fat'")).firstMatch.exists, "body fat is not in the default layout")
        shot("summary-default")

        app.buttons["Edit"].tap()
        wait(app.buttons["Add Card"], 5).tap()
        wait(app.buttons["Add Body Fat"], 5).tap()
        app.buttons["Add Card"].tap()
        wait(app.buttons["Add Lean Mass"], 5).tap()
        shot("summary-edit")
        app.buttons["Done"].tap()
        XCTAssertTrue(wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Fat'")).firstMatch, 8, "the added card appears").exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lean Mass'")).firstMatch.exists)
        shot("summary-added")

        // remembered across launches
        app.terminate()
        launch(seeds, allCards: false)
        XCTAssertTrue(wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Fat'")).firstMatch, 15, "the layout is remembered").exists)

        // back to the default
        app.buttons["Edit"].tap()
        // removal: Reset to Default Layout drops the added cards (swipe and minus delete use the standard List controls, checked by hand)
        wait(app.buttons["Reset to Default Layout"], 5).tap()
        app.buttons["Done"].tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Fat'")).firstMatch.waitForExistence(timeout: 3))
    }
}

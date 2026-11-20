import XCTest

/// More flows on the COPY of the real data (simulator only).
final class RealDataFlowsTests: AppTestCase {

    // MARK: Plan: check-in

    func testCheckInTweakThenUndo() {
        launch()
        tab("Plan")
        wait(app.buttons["plan-more"], 12).tap(); wait(app.buttons["plan-more-checkin"], 8).tap()           // Plan > More > Check-in and history
        let tweak = wait(app.buttons["Tweak…"], 12, "the check-in should offer Tweak…")
        tweak.tap()
        wait(any("Tweak Targets"), 8)
        let cal = wait(app.textFields.firstMatch, 5); cal.clearAndType("2450")
        app.buttons["Save"].firstMatch.tap()
        // accepted: the done row appears, and Daily Targets shows the new calories
        XCTAssertTrue(wait(any("Targets updated"), 8).exists, "check-in should say targets were updated")
        // undo brings the proposal back
        app.buttons["Undo"].tap()
        XCTAssertTrue(wait(app.buttons["Tweak…"], 8).exists)
        XCTAssertFalse(any("Targets updated").exists)
    }

    func testCheckInKeepCurrent() {
        launch()
        tab("Plan")
        wait(app.buttons["plan-more"], 12).tap(); wait(app.buttons["plan-more-checkin"], 8).tap()           // Plan > More > Check-in and history
        wait(app.buttons["Keep current targets"], 12).tap()
        XCTAssertTrue(wait(any("Keeping current targets"), 8).exists)
        app.buttons["Undo"].tap()
        XCTAssertTrue(wait(app.buttons["Keep current targets"], 8).exists)
    }

    // MARK: phases

    func testPhasesAddEditDelete() {
        launch()
        tab("Plan")
        wait(app.buttons["plan-more"], 8).tap()
        wait(app.buttons["plan-more-phases"], 8).tap()
        wait(app.navigationBars["Diet Phases"])
        let beforeCount = app.buttons.matching(NSPredicate(format: "label CONTAINS 'weeks'")).count
        app.buttons["Add Phase"].tap()
        wait(any("New Phase"), 8)
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(wait(app.navigationBars["Diet Phases"], 8).exists)
        let afterCount = app.buttons.matching(NSPredicate(format: "label CONTAINS 'weeks'")).count
        XCTAssertGreaterThan(afterCount, beforeCount, "a phase should have been added")
        // delete the first row by swipe, confirming the dialog
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'weeks'")).firstMatch
        row.swipeLeft()
        wait(app.buttons["Delete"], 5).tap()
        wait(app.sheets.buttons["Delete Phase"], 5).tap()
        let deadline = Date().addingTimeInterval(8)
        func rows() -> Int { app.buttons.matching(NSPredicate(format: "label CONTAINS 'weeks'")).count }
        while rows() >= afterCount && Date() < deadline { sleep(1) }
        XCTAssertLessThan(rows(), afterCount, "the phase should be gone after confirming Delete")
    }

    // MARK: Settings

    func testEverySettingsRowOpensAndCloses() {
        launch(["-openSettings", "YES"], tabBar: false)
        wait(app.navigationBars["Settings"])
        for row in ["Goal Type", "Energy Profile", "Daily Targets", "Food Logging", "Weight Trend"] {
            let b = app.buttons[row].firstMatch
            if !b.exists { app.swipeUp() }
            wait(b, 5, "Settings row \(row) missing").tap()
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()                          // back
            wait(app.navigationBars["Settings"], 5)
        }
        shot("settings")
    }

    func testChangingATargetInSettingsShowsTheBelowFloorWarning() {
        launch(["-openSettings", "YES"], tabBar: false)
        wait(app.buttons["Daily Targets"].firstMatch).tap()
        let cal = wait(app.textFields.firstMatch, 5); cal.clearAndType("1300")
        let typed = (cal.value as? String) ?? "nil"
        XCTAssertTrue(wait(any("coach floor"), 5, "typing 1,300 must warn that it is below the coach floor; the field holds '\(typed)'").exists)
        cal.clearAndType("2500")
        XCTAssertFalse(any("coach floor").exists)
    }

    // MARK: Add Food entry points

    func testDescribeParsesTextIntoItems() {
        launch(["-startTab", "food", "-openAddFood", "YES"])
        wait(app.buttons["Describe a Meal"]).tap()
        let box = app.textViews.firstMatch.waitForExistence(timeout: 8) ? app.textViews.firstMatch : wait(app.textFields.firstMatch, 8)
        box.tap(); box.typeText("2 eggs and a slice of toast")
        XCTAssertTrue(wait(any("Add "), 12).exists)
        shot("describe")
    }

    func testBarcodeSheetAcceptsATypedBarcode() {
        launch(["-startTab", "food", "-openAddFood", "YES"])
        wait(app.buttons["Scan Barcode"]).tap()
        let f = wait(app.textFields["Barcode digits"], 10, "barcode text entry missing"); f.tap(); f.typeText("0049000028911")
        let look = app.buttons["Look Up"]; wait(look).tap()
        // either a found card or a not-found state; the point is it neither crashes nor dead-ends
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 20) || app.staticTexts.count > 3)
        shot("barcode-result")
    }

    func testLabelAndPhotoSheetsOpenWithTheirFallbacks() {
        launch(["-startTab", "food", "-openAddFood", "YES"])
        wait(app.buttons["Scan Label"]).tap()
        XCTAssertTrue(wait(any("Choose Label Photo"), 10, "label scanner should offer a photo fallback in the simulator").exists)
        app.buttons["Close"].firstMatch.tap()
        wait(app.buttons["Log from a Photo"]).tap()
        XCTAssertTrue(wait(any("Choose Photo"), 10).exists)
    }

    func testRecipeCanBeStartedAndCancelled() {
        launch(["-startTab", "food", "-openAddFood", "YES"])
        wait(app.buttons["Create"]).tap()
        wait(app.buttons["New Recipe"]).tap()
        let name = wait(app.textFields.firstMatch, 8); name.tap(); name.typeText("Test bowl")
        XCTAssertTrue(wait(app.buttons["Add Ingredient"], 5).exists)
        app.navigationBars.buttons.firstMatch.tap()              // the recipe is a pushed page now: Back, then Close
    }

    // MARK: text sizes

    func testEveryTabSurvivesXLAndXXLText() {
        for size in ["XL", "XXL"] {
            launch(large: size)
            for t in ["Summary", "Food", "Plan", "Search"] { tab(t); XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5)) }
            shot("tabs-\(size)")
        }
    }
}

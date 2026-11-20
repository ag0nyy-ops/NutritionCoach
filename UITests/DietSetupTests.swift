import XCTest

/// Guided diet setup: offered once as a sheet the first time the Plan tab opens with no program chosen; skippable; never again on its own.
final class DietSetupTests: AppTestCase {
    func testSkipLeavesTheBalancedDefaultAndNeverPresentsAgain() {
        launch(["-startTab", "plan", "-dietSetupReset", "YES"])
        XCTAssertTrue(wait(any("What's your goal?"), 10, "the sheet should appear the first time Plan opens").exists)
        shot("diet-setup-q1")
        app.buttons["Skip"].tap()
        XCTAssertFalse(any("What's your goal?").waitForExistence(timeout: 3), "skip closes the sheet")
        // the balanced default is in effect: 2.2 g/kg protein (Plan > More)
        wait(app.buttons["plan-more"], 8).tap()
        XCTAssertTrue(wait(any("Balanced"), 8, "skipping leaves the balanced default split").exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.terminate()
        launch(["-startTab", "plan"])
        wait(app.navigationBars["Plan"], 10)
        XCTAssertFalse(any("What's your goal?").waitForExistence(timeout: 4), "it never presents itself again")
        // the row to redo it is there and works
        wait(app.buttons["plan-more"], 8).tap()
        wait(app.buttons["plan-more-diet-setup"], 8, "More should have a row that reopens the setup").tap()
        XCTAssertTrue(wait(any("What's your goal?"), 8).exists)
        app.buttons["Skip"].tap()
    }

    func testCompletingTheFiveQuestionsEndsOnAnEditableSummaryAndSaves() {
        launch(["-startTab", "plan", "-dietSetupReset", "YES"])
        XCTAssertTrue(wait(any("What's your goal?"), 10).exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lose fat'")).firstMatch.tap()
        app.buttons["Next"].tap()
        XCTAssertTrue(wait(any("How do you train?"), 5).exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Strength training'")).firstMatch.tap()
        app.buttons["Next"].tap()
        XCTAssertTrue(wait(any("more carbs or more fat"), 5).exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'More fat'")).firstMatch.tap()
        app.buttons["Next"].tap()
        XCTAssertTrue(wait(any("When do you feel fullest?"), 5).exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'After protein and fat'")).firstMatch.tap()
        app.buttons["Next"].tap()
        XCTAssertTrue(wait(any("Which staples"), 5).exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Nuts'")).firstMatch.tap(); app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Oil'")).firstMatch.tap()
        app.buttons["See My Split"].tap()
        XCTAssertTrue(wait(any("Your Split"), 5).exists || any("kcal target").waitForExistence(timeout: 5))
        XCTAssertTrue(any("Protein").exists && any("Carbs").exists && any("Fat").exists)
        XCTAssertTrue(app.steppers.count >= 2, "protein and fat are editable")
        shot("diet-setup-summary")
        app.buttons["Save"].tap()
        XCTAssertFalse(any("Your Split").waitForExistence(timeout: 3))
        wait(app.buttons["plan-more"], 8).tap()
        XCTAssertTrue(wait(any("Guided"), 8, "the More row now says Guided").exists)
    }
}

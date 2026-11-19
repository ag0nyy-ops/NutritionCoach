import XCTest

/// Edge cases the real data does not cover. Run after `RESET=1 shots/snap.sh ... -seedDemo...` has put seeded data in the simulator.
final class SeededTests: AppTestCase {
    let seeds = ["-seedDemoWeights", "YES", "-seedDemoFood", "YES", "-seedDemoExpenditure", "YES", "-seedDemoStrategy", "YES"]

    /// The calories the waiting check-in proposes ("2,350"). The seeded history moves a little from day to day, so a test reads it instead of assuming it.
    func proposedKcal() -> String {
        let label = wait(any("plan call for"), 15).label
        return label.components(separatedBy: "call for ")[1].components(separatedBy: " kcal")[0]
    }

    func testCheckInAcceptThenUndoRestoresTheTarget() {
        launch(seeds + ["-startTab", "plan"])
        XCTAssertTrue(waitForTargetCalories("2,500"), "the Plan tab leads with the daily target")
        let proposed = proposedKcal()
        // the check-in is one level down: Plan > Next Check-in
        let row = wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Next Check-in'")).firstMatch, 15)
        XCTAssertTrue(row.label.contains("Ready now"), row.label)
        row.tap()
        let accept = wait(app.buttons["Accept New Targets"], 15, "the seeded check-in should propose new targets")
        accept.tap()
        XCTAssertTrue(wait(any("Targets updated"), 8).exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(waitForTargetCalories(proposed), "the daily target should show the accepted \(proposed)")
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Next Check-in'")).firstMatch, 8).tap()
        wait(app.buttons["Undo"], 8).tap()
        XCTAssertTrue(wait(app.buttons["Accept New Targets"], 8).exists, "the proposal should be pending again")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(waitForTargetCalories("2,500"), "Undo should restore the 2,500 target")
    }

    func testCheckInIsAcceptedInOneTapFromPlanAndTweakedInTwo() {
        launch(seeds + ["-startTab", "plan"])
        XCTAssertTrue(waitForTargetCalories("2,500"))
        let proposed = proposedKcal()
        wait(app.buttons["checkin-inline-answer"], 15, "a waiting check-in is answered on the Plan screen").tap()          // tap 1: accepted
        XCTAssertTrue(waitForTargetCalories(proposed), "one tap applies the proposed \(proposed)")
        XCTAssertFalse(app.buttons["checkin-inline-answer"].exists)
        wait(app.buttons["Undo"], 8, "Undo stays in sight after a one-tap answer").tap()
        XCTAssertTrue(waitForTargetCalories("2,500"))
        wait(app.buttons["checkin-inline-tweak"], 8).tap()                                                                  // tap 1: the sheet
        wait(any("Tweak Targets"), 8)
        app.buttons["Save"].tap()                                                                                           // tap 2: saved
        XCTAssertTrue(waitForTargetCalories(proposed), "saving the untouched sheet applies the proposal")
        wait(app.buttons["Undo"], 8).tap()
        XCTAssertTrue(waitForTargetCalories("2,500"))
    }

    func testGoalSegmentChangesTheGoalInPlaceWithoutASheet() {
        launch(seeds + ["-startTab", "plan"])
        wait(app.navigationBars["Plan"], 15)
        XCTAssertTrue(wait(any("of the way from 196.0 to 168.0 lb"), 15).exists, "the seeded goal is Lose to 168")
        app.buttons["Maintain"].tap()
        XCTAssertTrue(wait(any("Holding your weight"), 8).exists, "Maintain applies at once")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Daily target, 2,500 kcal'")).firstMatch.waitForExistence(timeout: 3),
                       "and today's target moves to maintenance immediately, not at the next check-in")
        XCTAssertTrue(app.navigationBars["Plan"].exists, "and without a sheet")
        XCTAssertFalse(app.navigationBars["About You"].exists || app.navigationBars["Your Goal"].exists)
        app.buttons["Lose"].tap()
        let field = wait(app.textFields["goal-weight-field"], 8, "Lose needs a goal weight, asked for right there")
        XCTAssertTrue(app.navigationBars["Plan"].exists)
        field.typeText("190")
        XCTAssertTrue(wait(any("must be below"), 5).exists, "a goal above your weight is refused with a reason")
        XCTAssertFalse(app.buttons["Switch to Lose"].isEnabled)
        for _ in 0..<3 { field.typeText(XCUIKeyboardKey.delete.rawValue) }
        field.typeText("170")
        app.buttons["Switch to Lose"].tap()
        XCTAssertTrue(wait(any("170.0 lb"), 8, "the new goal weight shows in the goal caption").exists)
        XCTAssertFalse(app.textFields["goal-weight-field"].exists)
        // picking Gain asks again; going back to the current segment cancels without changing anything
        app.buttons["Gain"].tap()
        wait(app.textFields["goal-weight-field"], 8)
        app.buttons["Lose"].tap()
        XCTAssertFalse(app.textFields["goal-weight-field"].exists)
        XCTAssertTrue(any("170.0 lb").exists, "still the Lose goal")
        shot("plan-goal-inline")
    }

    func testSummaryAddIsAPullDownMenu() {
        launch(seeds)
        wait(app.buttons["Add"], 15).tap()
        wait(app.buttons["Body Fat"], 5)
        XCTAssertEqual(app.sheets.count, 0, "a pull-down menu, not an action sheet")
        app.buttons["Weight"].tap()
        XCTAssertTrue(wait(app.buttons["Save"], 8, "Weight opens the weigh-in sheet").exists)
    }

    func testPlanFirstScreenIsSixRowsAndAdvancedHoldsTheRest() {
        launch(seeds + ["-startTab", "plan"])
        wait(app.navigationBars["Plan"], 15)
        for label in ["Lose", "Maintain", "Gain"] { XCTAssertTrue(app.buttons[label].exists, label) }
        XCTAssertTrue(any("Rate").exists); XCTAssertTrue(any("Daily target").exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Diet Style'")).firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Diet Phases'")).firstMatch.exists, "phases are not on the first screen")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Schedule'")).firstMatch.exists)
        XCTAssertLessThanOrEqual(app.cells.count, 8, "goal, rate, daily target, diet style, next check-in, its answer row while a check-in waits, Advanced (the list reports its footer as one more cell)")
        shot("plan-first-screen")
        app.buttons["Advanced"].tap()
        wait(app.navigationBars["Advanced"], 8)
        for label in ["Diet Phases", "Macro Split", "Schedule"] { XCTAssertTrue(any(label).exists, label) }
        for _ in 0..<2 { app.swipeUp() }
        XCTAssertTrue(wait(any("Coach Floor"), 5).exists); XCTAssertTrue(any("900 kcal").exists, "the manual floor is stated")
        XCTAssertTrue(any("1.0% of body weight a week").exists); XCTAssertTrue(any("0.5% of body weight a week").exists)
        shot("plan-advanced")
    }

    func testRingsCardOpensTheDetailScreenWithDayAndWeek() {
        launch(seeds)
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calories, '")).firstMatch
        wait(card, 15, "the rings card should be one button starting with Calories")
        XCTAssertTrue(card.label.contains("Carbs") && card.label.contains("Protein") && card.label.contains("Fat"), card.label)
        card.tap()
        XCTAssertTrue(wait(app.navigationBars["Calories"], 8).exists)
        XCTAssertTrue(wait(any("By Meal"), 5).exists, "Day shows the breakdown by meal")
        app.buttons["Week"].tap()
        XCTAssertTrue(wait(any("Last 7 Days"), 5, "Week shows the 7-day chart").exists)
        app.buttons["Protein"].firstMatch.tap()
        XCTAssertTrue(wait(app.navigationBars["Protein"], 5).exists)
    }

    /// The Plan tab's big daily target reads `value`.
    func waitForTargetCalories(_ value: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Daily target, \(value) kcal")).firstMatch.waitForExistence(timeout: 10)
    }

    func testRateSliderKeepsItsRealValueAfterSwitchingUnits() {
        launch(seeds + ["-startTab", "plan"])
        for _ in 0..<3 { app.swipeUp() }
        let before = wait(any("Rate"), 8)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'lb/wk'")).count > 0, "rate should read in lb first")
        // Settings > Units > kg
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        app.buttons["Profile and Settings"].tap()
        wait(app.navigationBars["Settings"], 8)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch.tap()
        wait(app.buttons["kg"], 5).tap()
        app.buttons["Done"].firstMatch.tap()
        for _ in 0..<3 { app.swipeUp() }
        let kgRates = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kg/wk'"))
        XCTAssertTrue(kgRates.firstMatch.waitForExistence(timeout: 10), "rate should now read in kg")
        let text = kgRates.allElementsBoundByIndex.map { $0.label }.joined(separator: " | ")
        XCTAssertFalse(text.contains("1.0 kg/wk"), "the lb number must not be reinterpreted as kg (it would be 2.2x too fast): \(text)")
        _ = before
        shot("rate-after-kg")
        // put the unit back so later tests start in lb
        for _ in 0..<3 { app.swipeDown() }
        app.buttons["Profile and Settings"].tap()
        wait(app.navigationBars["Settings"], 8)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch.tap()
        wait(app.buttons["lb"], 5).tap()
        app.buttons["Done"].firstMatch.tap()
    }

    func testAggressiveBannerShowsEverywhere() {
        launch(seeds + ["-aggressiveDay", "3", "-startTab", "summary"])
        XCTAssertTrue(wait(any("Aggressive cut"), 12).exists)
        XCTAssertTrue(any("day 3 of max 7").exists)
        tab("Food"); XCTAssertTrue(wait(any("Aggressive cut"), 8).exists)
        tab("Plan"); XCTAssertTrue(wait(any("Aggressive cut"), 8).exists)
    }

    func testEnergyScreenOpensWithSeededHistory() {
        launch(seeds + ["-openRoute", "energy"], tabBar: false)
        wait(app.navigationBars["Expenditure"], 12)
        XCTAssertTrue(wait(any("kcal/day"), 8).exists)
    }
}

/// Each needs `shots/first_launch_sim.sh` first (empty store, no preferences).
final class FirstLaunchTests: AppTestCase {
    func testFirstLaunchIsAQuietCardNotABlockingScreen() {
        launch()
        let setUp = wait(app.buttons["Set Up"], 12, "first launch should show the Set Up card on Summary")
        // not blocking: tabs still work
        tab("Food"); XCTAssertTrue(wait(app.buttons["Log"], 8).exists)
        tab("Summary")
        setUp.tap()
        wait(any("About You"), 8)
        shot("first-launch-step1")
        app.buttons["Not Now"].firstMatch.tap()
        XCTAssertFalse(app.buttons["Set Up"].waitForExistence(timeout: 4), "Not Now should dismiss the card for good")
    }

    func testCompletingTheThreeShortSteps() {
        launch()
        wait(app.buttons["Set Up"], 12).tap()
        wait(any("About You"), 8)
        XCTAssertFalse(app.buttons["Continue"].isEnabled, "Continue should wait for the required facts")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sex'")).firstMatch.tap()
        wait(app.buttons["Male"], 5).tap()
        let age = wait(app.textFields["Years"], 5); age.tap(); age.typeText("30")
        let weight = wait(app.textFields["0.0"], 5); weight.tap(); weight.typeText("180")
        if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Continue"].isEnabled, "Continue should be enabled once sex, age, height and weight are set")
        app.buttons["Continue"].tap()
        wait(any("Your Goal"), 8)
        shot("first-launch-step2")
        app.buttons.matching(NSPredicate(format: "label == 'Lose'")).firstMatch.tap()
        let goal = wait(app.textFields["0.0"], 5); goal.tap(); goal.typeText("170")
        if app.buttons["Done"].exists { app.buttons["Done"].firstMatch.tap() }
        app.buttons["Continue"].tap()
        wait(any("Activity"), 8)
        shot("first-launch-step3")
        app.buttons["Start Plan"].tap()
        // a plan exists: the Summary now shows a calorie target instead of the setup card
        XCTAssertFalse(app.buttons["Set Up"].waitForExistence(timeout: 6))
        XCTAssertTrue(wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calories, ' AND label CONTAINS ' left'")).firstMatch, 10, "the rings card should now show a target and what is left").exists)
        shot("first-launch-done")
    }
}

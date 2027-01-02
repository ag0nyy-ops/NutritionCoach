import XCTest

/// Edge cases the real data does not cover. Run after `RESET=1 shots/snap.sh ... -seedDemo...` has put seeded data in the simulator.
final class SeededTests: AppTestCase {
    let seeds = ["-seedDemoWeights", "YES", "-seedDemoFood", "YES", "-seedDemoExpenditure", "YES", "-seedDemoStrategy", "YES"]

    /// The calories the waiting check-in suggests ("2,350" from "Suggested: 2,350 kcal (−150)"). The seeded history moves a little from day to day,
    /// so a test reads it instead of assuming it.
    func suggestedKcal() -> String {
        let label = wait(app.descendants(matching: .any)["plan-checkin-suggestion"], 15).label
        return label.components(separatedBy: "Suggested: ")[1].components(separatedBy: " kcal")[0]
    }

    func testCheckInAcceptThenUndoRestoresTheTarget() {
        launch(seeds + ["-startTab", "plan"])
        XCTAssertTrue(waitForTargetCalories("2,500"), "the Plan tab leads with the daily target")
        let suggested = suggestedKcal()
        wait(app.buttons["plan-checkin-accept"], 15).tap()                                  // one tap
        XCTAssertTrue(waitForTargetCalories(suggested), "the daily target should show the accepted \(suggested)")
        XCTAssertTrue(wait(any("Targets updated"), 8).exists)
        XCTAssertFalse(app.buttons["plan-checkin-accept"].exists)
        wait(app.buttons["plan-checkin-undo"], 8, "Undo is shown after Accept").tap()
        XCTAssertTrue(waitForTargetCalories("2,500"), "Undo should restore the 2,500 target")
        XCTAssertTrue(wait(app.buttons["plan-checkin-accept"], 8).exists, "the suggestion is waiting again")
    }

    func testCheckInIsAdjustedInTwoTaps() {
        launch(seeds + ["-startTab", "plan"])
        XCTAssertTrue(waitForTargetCalories("2,500"))
        let suggested = suggestedKcal()
        wait(app.buttons["plan-checkin-adjust"], 15).tap()                                  // tap 1: the sheet
        wait(any("Tweak Targets"), 8)
        app.buttons["Save"].tap()                                                           // tap 2: saved
        XCTAssertTrue(waitForTargetCalories(suggested), "saving the untouched sheet applies the suggestion")
        wait(app.buttons["plan-checkin-undo"], 8).tap()
        XCTAssertTrue(waitForTargetCalories("2,500"))
    }

    func testCheckInDetailsAreInMore() {
        launch(seeds + ["-startTab", "plan"])
        wait(app.buttons["plan-more"], 15).tap()
        wait(app.buttons["plan-more-checkin"], 8).tap()
        XCTAssertTrue(wait(app.buttons["Accept New Targets"], 8, "the full check-in (numbers, diet break, history) is one level down in More").exists)
    }

    func testGoalSegmentChangesTheGoalInPlaceWithoutASheet() {
        launch(seeds + ["-startTab", "plan"])
        wait(app.navigationBars["Plan"], 15)
        XCTAssertTrue(wait(any("to 168.0 lb"), 15).exists, "the seeded goal is Lose to 168")
        wait(app.segmentedControls["plan-goal-picker"], 8)
        app.buttons["Maintain"].tap()
        XCTAssertTrue(wait(any("Holding your weight"), 8).exists, "Maintain applies at once")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Daily target, 2,500 kcal'")).firstMatch.waitForExistence(timeout: 3),
                       "and today's target moves to maintenance immediately, not at the next check-in")
        XCTAssertTrue(app.navigationBars["Plan"].exists, "and without a sheet")
        XCTAssertFalse(app.navigationBars["About You"].exists || app.navigationBars["Your Goal"].exists)
        // Lose needs a goal weight: the rate screen is pushed (not a sheet) and asks for it
        app.buttons["Lose"].tap()
        let field = wait(app.textFields["plan-goal-weight-field"], 8, "Lose needs a goal weight, asked for on the rate screen")
        XCTAssertTrue(app.navigationBars["Rate"].exists)
        field.tap(); field.typeText("190")
        XCTAssertTrue(wait(any("must be below"), 5).exists, "a goal above your weight is refused with a reason")
        XCTAssertFalse(app.buttons["plan-goal-weight-save"].isEnabled)
        for _ in 0..<3 { field.typeText(XCUIKeyboardKey.delete.rawValue) }
        field.typeText("170")
        app.buttons["plan-goal-weight-save"].tap()
        XCTAssertTrue(wait(app.navigationBars["Plan"], 8).exists, "switching goes back to the Plan screen")
        XCTAssertTrue(wait(any("170.0 lb"), 8, "the new goal weight shows under the picker").exists)
        // Gain asks again; backing out changes nothing
        app.buttons["Gain"].tap()
        wait(app.textFields["plan-goal-weight-field"], 8)
        app.navigationBars.buttons.firstMatch.tap()
        wait(app.navigationBars["Plan"], 8)
        XCTAssertTrue(any("170.0 lb").exists, "still the Lose goal")
        shot("plan-goal-rate-screen")
    }

    func testSummaryAddIsAPullDownMenu() {
        launch(seeds)
        wait(app.buttons["Add"], 15).tap()
        wait(app.buttons["Body Fat"], 5)
        XCTAssertEqual(app.sheets.count, 0, "a pull-down menu, not an action sheet")
        app.buttons["Weight"].tap()
        XCTAssertTrue(wait(app.buttons["Save"], 8, "Weight opens the weigh-in sheet").exists)
    }

    func testPlanRootIsThreeSectionsAndMoreHoldsTheRest() {
        launch(seeds + ["-startTab", "plan"])
        wait(app.navigationBars["Plan"], 15)
        for header in ["Today", "Goal", "Weekly Check-in"] { XCTAssertTrue(app.staticTexts[header].exists, header) }
        XCTAssertTrue(app.staticTexts["plan-daily-target"].exists); XCTAssertTrue(app.staticTexts["plan-macros"].exists || app.otherElements["plan-macros"].exists || any("Protein").exists)
        for label in ["Lose", "Maintain", "Gain"] { XCTAssertTrue(app.buttons[label].exists, label) }
        XCTAssertTrue(app.buttons["plan-rate-row"].exists); XCTAssertTrue(app.buttons["plan-more"].exists)
        XCTAssertTrue(app.buttons["plan-checkin-accept"].exists && app.buttons["plan-checkin-adjust"].exists)
        let accept = app.buttons["plan-checkin-accept"].frame, adjust = app.buttons["plan-checkin-adjust"].frame
        XCTAssertEqual(accept.height, adjust.height, accuracy: 1, "Accept and Adjust are the same height")
        XCTAssertEqual(accept.width, adjust.width, accuracy: 1, "and the same width")
        // none of the rest is on the root
        for label in ["Redo Diet Setup", "Diet Style", "Diet Phases", "Advanced", "Coach Floor"] {
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch.exists, "\(label) is under More, not on the Plan screen")
        }
        XCTAssertLessThanOrEqual(app.cells.count, 14, "target, macros, goal, rate, progress, suggestion, buttons, details, More (the list reports each section's header and footer as cells too)")
        shot("plan-root")
        app.buttons["plan-more"].tap()
        wait(app.navigationBars["More"], 8)
        for id in ["plan-more-diet-setup", "plan-more-phases", "plan-more-checkin", "plan-more-advanced"] { XCTAssertTrue(app.buttons[id].exists, id) }
        app.buttons["plan-more-advanced"].tap()
        wait(app.navigationBars["Advanced"], 8)
        for label in ["Macro Split", "Schedule"] { XCTAssertTrue(any(label).exists, label) }
        // the floors and caps are stated once, here
        for _ in 0..<4 where !any("Fastest Gain").exists { app.swipeUp() }
        XCTAssertTrue(any("Coach Floor").exists); XCTAssertTrue(any("900 kcal").exists, "the manual floor is stated")
        XCTAssertTrue(any("1.5% of body weight a week").exists); XCTAssertTrue(any("0.5% of body weight a week").exists)
        shot("plan-advanced")
    }

    func testPlanReflowsAtAX5AndTheCheckInButtonsStack() {
        launch(seeds + ["-startTab", "plan"], large: "AccessibilityXXXL")
        let accept = app.buttons["plan-checkin-accept"], adjust = app.buttons["plan-checkin-adjust"]
        for _ in 0..<8 where !(accept.exists && adjust.exists && accept.isHittable && adjust.isHittable) { app.swipeUp() }
        XCTAssertTrue(accept.exists && adjust.exists, "both buttons are reachable by scrolling")
        XCTAssertGreaterThanOrEqual(adjust.frame.minY, accept.frame.maxY, "at AX5 Accept and Adjust are stacked, not side by side")
        XCTAssertEqual(accept.frame.width, adjust.frame.width, accuracy: 1, "equal widths")
        XCTAssertEqual(accept.frame.height, adjust.frame.height, accuracy: 1, "equal heights")
        shot("plan-ax5-checkin")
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

    func testRateScreenKeepsItsRealValueAfterSwitchingUnits() {
        launch(seeds + ["-startTab", "plan"])
        wait(app.buttons["plan-rate-row"], 10).tap()
        wait(app.navigationBars["Rate"], 8)
        XCTAssertTrue(wait(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'lb/wk'")).firstMatch, 8).exists, "rate should read in lb first")
        app.navigationBars.buttons.firstMatch.tap()
        // Settings > Units > kg
        app.buttons["plan-settings"].tap()
        wait(app.navigationBars["Settings"], 8)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch.tap()
        wait(app.buttons["kg"], 5).tap()
        app.buttons["Done"].firstMatch.tap()
        wait(app.buttons["plan-rate-row"], 10).tap()
        let kgRates = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kg/wk'"))
        XCTAssertTrue(kgRates.firstMatch.waitForExistence(timeout: 10), "rate should now read in kg")
        let text = kgRates.allElementsBoundByIndex.map { $0.label }.joined(separator: " | ")
        XCTAssertFalse(text.contains("1.0 kg/wk"), "the lb number must not be reinterpreted as kg (it would be 2.2x too fast): \(text)")
        shot("rate-after-kg")
        // put the unit back so later tests start in lb
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["plan-settings"].tap()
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
        tab("Plan"); XCTAssertTrue(wait(any("Below your"), 8).exists, "the Plan screen says it in a plain footer line")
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

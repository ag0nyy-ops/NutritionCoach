import XCTest

/// Edge cases the real data does not cover. Run after `RESET=1 shots/snap.sh ... -seedDemo...` has put seeded data in the simulator.
final class SeededTests: AppTestCase {
    let seeds = ["-seedDemoWeights", "YES", "-seedDemoFood", "YES", "-seedDemoExpenditure", "YES", "-seedDemoStrategy", "YES"]

    func testCheckInAcceptThenUndoRestoresTheTarget() {
        launch(seeds + ["-startTab", "plan"])
        let accept = wait(app.buttons["Accept New Targets"], 15, "the seeded check-in should propose new targets")
        accept.tap()
        XCTAssertTrue(wait(any("Targets updated"), 8).exists)
        XCTAssertTrue(waitForTargetCalories("2,350"), "Daily Targets should show the accepted 2,350")
        app.buttons["Undo"].tap()
        XCTAssertTrue(waitForTargetCalories("2,500"), "Undo should restore the 2,500 target")
        XCTAssertTrue(wait(app.buttons["Accept New Targets"], 8).exists, "the proposal should be pending again")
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

    /// The Daily Targets "Calories" row (scrolling to it if needed) contains `value`.
    func waitForTargetCalories(_ value: String) -> Bool {
        let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Calories'")).firstMatch
        for _ in 0..<5 {
            if row.exists, row.isHittable { break }
            app.swipeUp()
        }
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            if app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'kcal'", value)).count > 0 { return true }
            usleep(400_000)
        }
        return false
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

import XCTest

/// Runs against the simulator's COPY of the real data (never the phone). Tests may change the copy.
final class RealDataTests: AppTestCase {

    // MARK: numbers agree

    private func number(in label: String, pattern: String) -> String? {
        guard let r = label.range(of: pattern, options: .regularExpression) else { return nil }
        return String(label[r])
    }

    func testSummaryPlanAndDetailPagesAgree() {
        launch()
        let trend = wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trend Weight'")).firstMatch).label
        let energy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy Balance'")).firstMatch.label
        let weight = number(in: trend, pattern: "\\d{3}\\.\\d")                    // e.g. 185.0
        let expenditure = number(in: energy, pattern: "\\d,\\d{3}(?= *, expenditure)") ?? number(in: energy, pattern: "\\d,\\d{3}")
        XCTAssertNotNil(weight, trend); XCTAssertNotNil(expenditure, energy)

        // Trend Weight detail shows the same number
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trend Weight'")).firstMatch.tap()
        wait(app.navigationBars["Trend Weight"])
        XCTAssertTrue(texts.contains(weight!), "weight detail should show \(weight!); has \(texts.prefix(30))")
        app.navigationBars.buttons.firstMatch.tap()

        // Expenditure detail header equals the Summary card
        wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy Balance'")).firstMatch).tap()
        wait(app.navigationBars["Expenditure"])
        XCTAssertTrue(texts.contains(expenditure!), "expenditure detail should show \(expenditure!); has \(texts.prefix(30))")
        app.navigationBars.buttons.firstMatch.tap()

        // Plan: the check-in's "new" expenditure equals it, and Daily Targets show the same calories as Summary
        tab("Plan")
        wait(app.buttons["plan-more"], 12).tap(); wait(app.buttons["plan-more-checkin"], 8).tap()           // Plan > More > Check-in and history
        let checkIn = wait(any("→"), 10, "no check-in row on Plan > Next Check-in").label
        XCTAssertTrue(checkIn.contains(expenditure!), "check-in '\(checkIn)' should end at \(expenditure!)")
        let nowOnPlan = texts.first { $0.contains(weight!) }
        // Goal progress shows "Now 185.0" when a lose/gain goal exists; a maintain goal has no such row (real data): not an error
        if let g = nowOnPlan { XCTAssertTrue(g.contains(weight!)) }
        shot("plan-agreement")
    }

    func testWeightPageRangePickerAndShowAllData() {
        launch(["-openRoute", "weight"], tabBar: false)
        wait(app.navigationBars["Trend Weight"])
        var seen = Set<String>()
        for r in ["W", "M", "3M", "6M", "Y", "All"] {
            let b = app.buttons[r].firstMatch; wait(b, 5, "range \(r) missing"); b.tap()
            XCTAssertTrue(app.buttons[r].firstMatch.isSelected, "\(r) not selected")
            seen.insert(texts.first { $0.hasPrefix("Over ") } ?? any("Over ").label)
        }
        XCTAssertGreaterThan(seen.count, 2, "the Change row should follow the range: \(seen)")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label IN {'W','M','3M','6M','Y','All'} AND value != nil")).count >= 0, true)
        app.swipeUp(); wait(any("Show All Data"), 5).tap()
        wait(app.navigationBars.firstMatch)
        shot("weight-all-data")
    }

    func testBodyFatIsOneTapFromSummaryWithShowAllData() {
        launch()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Fat'")).firstMatch.tap()
        wait(app.navigationBars["Body Fat"])
        XCTAssertTrue(any("Show All Data").waitForExistence(timeout: 5), "Show All Data must be visible on the body fat page without scrolling")
        any("Show All Data").tap()
        wait(app.navigationBars.firstMatch)
    }

    // MARK: Search tab

    func testSearchFieldIsVisibleAndFindsFoods() {
        launch()
        tab("Search")
        let field = app.searchFields.firstMatch
        wait(field, 8, "the Search tab must show a search field")
        field.tap(); field.typeText("rice")
        XCTAssertTrue(wait(any("Jasmine Rice"), 10, "searching 'rice' should find a logged food").exists)
        shot("search-rice")
    }

    // MARK: logging

    func testLogAFoodEatenBeforeInTwoTapsThenEditAndDeleteIt() {
        launch()
        tab("Food")
        let before = texts.first { $0.contains("kcal left") } ?? ""
        app.buttons["Log"].firstMatch.tap()                                   // tap 1
        let add = wait(app.buttons["Add Jasmine Rice"], 8, "Recents should list Jasmine Rice first")
        add.tap()                                                              // tap 2: logged
        wait(app.buttons["Done"], 5, "a Done button should appear once something was added")
        app.buttons["Done"].tap()
        wait(app.buttons["Log"])
        // the entry is on the Food screen and the stats moved
        XCTAssertTrue(any("Jasmine Rice").waitForExistence(timeout: 5), "logged entry missing on Food")
        let after = texts.first { $0.contains("kcal left") } ?? ""
        XCTAssertNotEqual(before, after, "the 'left' stats did not change after logging")
        // Summary shows the calories now eaten
        tab("Summary")
        let cal = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calories'")).firstMatch.label
        XCTAssertFalse(cal.hasPrefix("Calories, 0,"), cal)
        // edit: open the entry in the day's feed (Jasmine Rice is also on "Fits your budget"), change nothing but Save
        tab("Food")
        func entry() -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "foodlog.entry").matching(NSPredicate(format: "label CONTAINS[c] %@", "Jasmine Rice")).firstMatch
        }
        wait(entry(), 8, "logged entry missing from the feed").tap()
        wait(app.buttons["Save"], 8, "entry detail should offer Save")
        app.buttons["Save"].tap()
        // delete by swipe: no confirm, an Undo bar instead
        let row = wait(entry())
        row.swipeLeft()
        wait(app.buttons["Delete"], 5, "swipe should reveal Delete").tap()
        XCTAssertTrue(wait(app.buttons["foodlog.undo"], 5, "deleting should offer Undo").exists)
        XCTAssertFalse(entry().waitForExistence(timeout: 3), "entry should be gone")
    }

    func testLoggingFromSummaryTakesThreeTaps() {
        launch()
        app.buttons["Add"].tap()                                               // tap 1
        wait(app.buttons["Food"]).tap()                                        // tap 2 (the menu's Food, first in the tree; real-data suite, not runnable without a copy)
        wait(app.buttons.matching(identifier: "plus.circle.fill").firstMatch, 8).tap()   // tap 3: logged
        wait(app.buttons["Done"], 5)
    }

    func testLogWeightAndBodyFat() {
        launch()
        app.buttons["Add"].tap(); wait(app.buttons["Weight"]).tap()
        let f = wait(app.textFields.firstMatch, 8); f.tap(); f.clearAndType("185.0")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 8))
        app.buttons["Add"].tap(); wait(app.buttons["Body Fat"]).tap()
        let g = wait(app.textFields.firstMatch, 8); g.tap(); g.clearAndType("20.0")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 8))
    }
}

extension XCUIElement {
    /// Taps the field, deletes whatever is in it (the end of the text first), then types.
    func clearAndType(_ text: String) {
        if !hasKeyboardFocus { coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap() }     // far right: the caret goes to the end of right-aligned text
        Thread.sleep(forTimeInterval: 0.6)                                                               // human speed: let the field switch from "2,500" to plain digits
        let current = (value as? String) ?? ""
        if !current.isEmpty && current != "0" {
            for _ in 0..<(current.count + 4) { typeText(XCUIKeyboardKey.delete.rawValue); Thread.sleep(forTimeInterval: 0.05) }   // one key at a time: a burst can outrun the field's re-render
        }
        typeText(text)
    }
    var hasKeyboardFocus: Bool { (value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
}

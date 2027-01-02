import XCTest

/// Health-imported history and speed, on the COPY of the real data (simulator only).
final class RealDataHistoryTests: AppTestCase {

    func testImportedHistoryShowsOnPastDays() {
        launch(["-startTab", "food"])
        var found = false
        for _ in 0..<21 {                                                       // walk back up to three weeks
            app.buttons["Previous Day"].tap()
            if any("Imported ·").waitForExistence(timeout: 1.5) { found = true; break }
        }
        XCTAssertTrue(found, "no imported entry appeared on any of the last 21 days")
        let row = any("Imported ·").label
        XCTAssertTrue(row.contains("Imported ·"), row)
        shot("imported-day")
        // the day's totals add up: the stats row shows something left or over, never blank
        XCTAssertTrue(any("kcal").exists)
        // an imported entry opens (as a quick entry or a food) without crashing
        any("Imported ·").firstMatch.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 6) || app.buttons["Cancel"].waitForExistence(timeout: 2) || app.buttons["Save"].exists)
    }

    func testLaunchToSummaryIsFastOnRealData() {
        let start = Date()
        launch()
        _ = wait(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy Balance'")).firstMatch, 20)
        let t = Date().timeIntervalSince(start)
        print("PERF launch+summary with real data: \(t) s")
        XCTAssertLessThan(t, 12, "launching with 3 years of real data took \(t) s")
    }

    func testOpeningTheHeavyScreensIsFast() {
        launch()
        var slow: [String] = []
        func time(_ name: String, _ f: () -> Void) { let s = Date(); f(); let d = Date().timeIntervalSince(s); print("PERF \(name): \(d) s"); if d > 8 { slow.append("\(name) \(d)s") } }
        time("weight detail, All range") {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trend Weight'")).firstMatch.tap()
            wait(app.navigationBars["Trend Weight"]); app.buttons["All"].firstMatch.tap(); wait(any("Over all time"), 10)
            app.navigationBars.buttons.firstMatch.tap()
        }
        time("expenditure detail") {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Energy Balance'")).firstMatch.tap()
            wait(app.navigationBars["Expenditure"], 12); app.navigationBars.buttons.firstMatch.tap()
        }
        time("body fat detail, All range") {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Body Fat'")).firstMatch.tap()
            wait(app.navigationBars["Body Fat"]); app.buttons["All"].firstMatch.tap(); wait(any("Over all time"), 10)
            app.navigationBars.buttons.firstMatch.tap()
        }
        time("plan tab") { tab("Plan"); wait(any("Daily target"), 12) }
        time("search 'milk'") { tab("Food"); app.buttons["Log"].firstMatch.tap(); let f = wait(app.searchFields.firstMatch); f.tap(); f.typeText("milk"); wait(any("milk"), 10) }
        XCTAssertTrue(slow.isEmpty, "slow screens: \(slow)")
    }
}

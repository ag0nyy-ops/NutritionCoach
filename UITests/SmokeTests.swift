import XCTest

final class SmokeTests: AppTestCase {
    func testLaunchesAndEveryTabOpens() {
        launch()
        for t in ["Summary", "Food", "Plan"] {
            tab(t); shot("tab-\(t)")
            // from a clean store the Plan tab offers the diet setup once (by design); close it so the tab bar is reachable again
            if t == "Plan", app.buttons["Skip"].waitForExistence(timeout: 3) { app.buttons["Skip"].tap() }
        }
        XCTAssertTrue(app.tabBars.buttons["Plan"].isSelected)
        XCTAssertFalse(app.tabBars.buttons["Search"].exists, "the Search tab was removed")
    }
}

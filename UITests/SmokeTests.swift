import XCTest

final class SmokeTests: AppTestCase {
    func testLaunchesAndEveryTabOpens() {
        launch()
        for t in ["Summary", "Food", "Plan", "Search"] { tab(t); shot("tab-\(t)") }
        XCTAssertTrue(app.tabBars.buttons["Search"].isSelected)
    }
}

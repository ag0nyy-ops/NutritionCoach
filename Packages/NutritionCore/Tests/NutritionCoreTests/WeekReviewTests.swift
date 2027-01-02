import XCTest
@testable import NutritionCore

final class WeekReviewTests: XCTestCase {
    func test_loggingComesFirstThenProtein() {
        let r = WeekReview(days: [.init(kcal: 2000, protein: 80, sodiumMg: 3000), .init(kcal: 2200, protein: 90, sodiumMg: 3200)],
                           targetKcal: 2100, proteinTarget: 160, weighIns: 1)
        XCTAssertEqual(r.averageKcal, 2100)
        XCTAssertEqual(r.proteinDays, 0)
        XCTAssertEqual(r.improvements.count, 2)
        XCTAssertTrue(r.improvements[0].hasPrefix("2 of 7 days"))
        XCTAssertTrue(r.improvements[1].contains("75 g"))
    }

    func test_aGoodWeekHasNothingToFix() {
        let days = Array(repeating: WeekReview.Day(kcal: 2100, protein: 165, sodiumMg: 2000), count: 7)
        let r = WeekReview(days: days, targetKcal: 2100, proteinTarget: 160, weighIns: 6)
        XCTAssertEqual(r.proteinDays, 7)
        XCTAssertEqual(r.improvements, [])
    }

    func test_anEmptyWeekSaysToLog() {
        let r = WeekReview(days: [], targetKcal: 2100, proteinTarget: 160, weighIns: 4)
        XCTAssertNil(r.averageKcal)
        XCTAssertEqual(r.improvements.count, 1)
    }
}

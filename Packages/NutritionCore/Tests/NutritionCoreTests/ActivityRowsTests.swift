import XCTest
@testable import NutritionCore

final class ActivityRowsTests: XCTestCase {
    func test_watchWearerShowsAllThree() {
        XCTAssertEqual(ActivityRows.visible(moveGoal: 500, exerciseGoal: 30, standGoal: 12), [.move, .exercise, .stand])
    }
    func test_iPhoneOnlyShowsMoveOnly() {
        XCTAssertEqual(ActivityRows.visible(moveGoal: 400, exerciseGoal: nil, standGoal: nil), [.move])
        XCTAssertEqual(ActivityRows.visible(moveGoal: 400, exerciseGoal: 0, standGoal: 0), [.move])
    }
    func test_noGoalsMeansNothingToShow() {
        XCTAssertEqual(ActivityRows.visible(moveGoal: nil, exerciseGoal: nil, standGoal: nil), [])
        XCTAssertEqual(ActivityRows.visible(moveGoal: 0, exerciseGoal: 0, standGoal: 0), [])
    }
}

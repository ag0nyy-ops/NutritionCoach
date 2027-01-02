import XCTest
@testable import NutritionModels
@testable import NutritionCore

final class AutoCompleteDayTests: XCTestCase {
    func test_aDayCompletesItselfOnceItHasEnded() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Chicago")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 9))!
        let yesterday = cal.startOfDay(for: now.addingTimeInterval(-86_400)), today = cal.startOfDay(for: now)
        let days = ExpenditureBuilder.dayIntakes(entries: [(yesterday, 2000, false), (today, 800, false), (cal.startOfDay(for: now.addingTimeInterval(-2 * 86_400)), 2500, true)],
                                                 completeDays: [], calendar: cal, now: now)
        XCTAssertEqual(days.map(\.markedComplete), [false, true, false])      // an imported day keeps its own rules; today waits for midnight
    }
}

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

    func test_aHalfLoggedDayWaitsUntilYouCountIt() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Chicago")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 9))!
        func ago(_ n: Int) -> Date { cal.startOfDay(for: now.addingTimeInterval(-Double(n) * 86_400)) }
        let entries = [(ago(4), 2500.0, false), (ago(3), 2400.0, false), (ago(2), 2600.0, false), (ago(1), 700.0, false)]
        let days = ExpenditureBuilder.dayIntakes(entries: entries, completeDays: [], calendar: cal, now: now)
        XCTAssertEqual(days.map(\.markedComplete), [true, true, true, false], "700 kcal next to days of 2,500 looks half-logged")
        let counted = ExpenditureBuilder.dayIntakes(entries: entries, completeDays: [ago(1)], calendar: cal, now: now)
        XCTAssertEqual(counted.last?.markedComplete, true)
        // with no history yet, 1,000 kcal is the bar
        XCTAssertEqual(ExpenditureBuilder.dayIntakes(entries: [(ago(1), 900, false)], completeDays: [], calendar: cal, now: now).map(\.markedComplete), [false])
    }
}

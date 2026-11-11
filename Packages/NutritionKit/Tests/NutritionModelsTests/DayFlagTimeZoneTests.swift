import XCTest
import NutritionCore
@testable import NutritionModels

/// Stopgap for audit finding A1: a "day complete" flag written in one time zone must still count after the phone moves to another.
final class DayFlagTimeZoneTests: XCTestCase {
    private func cal(_ id: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: id)!; return c }

    func testCompleteFlagSurvivesEveryZoneChange() {
        let zones = ["America/Los_Angeles", "America/New_York", "America/Chicago", "Pacific/Auckland", "UTC"]
        for w in zones { for r in zones {
            let write = cal(w), read = cal(r)
            let day = write.startOfDay(for: write.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12))!)
            let entries = [(day: day, kcal: 2000.0, imported: false)]
            let out = ExpenditureBuilder.dayIntakes(entries: entries, completeDays: [day], calendar: read)
            XCTAssertEqual(out.count, 1, "\(w) -> \(r): the entry and its flag must land on one day")
            XCTAssertTrue(out.first?.markedComplete ?? false, "\(w) -> \(r): complete flag lost")
            XCTAssertEqual(out.first?.kcal, 2000)
        } }
    }

    func testFlagOnlyDayStillAppears() {
        let c = cal("America/New_York")
        let day = c.startOfDay(for: c.date(from: DateComponents(year: 2026, month: 11, day: 9))!)
        let out = ExpenditureBuilder.dayIntakes(entries: [], completeDays: [day], calendar: cal("America/Los_Angeles"))
        XCTAssertEqual(out.count, 1); XCTAssertTrue(out[0].markedComplete); XCTAssertEqual(out[0].kcal, 0)
    }
}

import XCTest
import NutritionCore
@testable import NutritionModels

final class WidgetSnapshotTests: XCTestCase {
    func test_snapshotRoundTripsThroughJSON() throws {
        let s = WidgetSnapshot.sample
        let data = try XCTUnwrap(WidgetSnapshotStore.encode(s))
        let back = try XCTUnwrap(WidgetSnapshotStore.decode(data))
        XCTAssertEqual(back.eatenKcal, 1482); XCTAssertEqual(back.targetKcal, 2500); XCTAssertEqual(back.weightSeriesKg.count, 30)
        XCTAssertEqual(back.bodyFatPercent, 19.7); XCTAssertEqual(back.expenditureConfidence, "Medium")
        XCTAssertEqual(back.updated.timeIntervalSince1970, s.updated.timeIntervalSince1970, accuracy: 1)
    }
    func test_anOlderOrPartialSnapshotStillDecodes() throws {
        let json = #"{"updated":0,"unit":"lb","eatenKcal":10,"eatenProtein":1,"eatenCarbs":2,"eatenFat":3,"weightSeriesKg":[],"bodyFatSeries":[],"leanSeries":[]}"#.data(using: .utf8)!
        let s = try XCTUnwrap(WidgetSnapshotStore.decode(json))
        XCTAssertEqual(s.eatenKcal, 10); XCTAssertNil(s.targetKcal); XCTAssertNil(s.trendKg)
    }
    func test_widgetKindsAreUnique() { XCTAssertEqual(Set(WidgetKinds.all).count, WidgetKinds.all.count) }

    func test_controlKindsAreUnique() {
        let kinds = [ControlKinds.logFood, ControlKinds.logWeight, ControlKinds.caloriesLeft]
        XCTAssertEqual(Set(kinds).count, kinds.count)
    }

    func test_yesterdaysEatenTotalsReadAsZeroToday_targetsCarryOver() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Chicago")!
        var s = WidgetSnapshot.sample
        s.updated = cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 22))!
        let sameDay = cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 23, minute: 30))!
        let nextDay = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 0, minute: 5))!
        XCTAssertEqual(s.asOf(sameDay, calendar: cal).eatenKcal, 1482)
        let next = s.asOf(nextDay, calendar: cal)
        XCTAssertEqual(next.eatenKcal, 0); XCTAssertEqual(next.eatenProtein, 0); XCTAssertEqual(next.eatenCarbs, 0); XCTAssertEqual(next.eatenFat, 0)
        XCTAssertEqual(next.targetKcal, 2500); XCTAssertEqual(next.trendKg, 79.6)
        XCTAssertEqual(s.kcalLeft(on: sameDay, calendar: cal), 1018)
        XCTAssertEqual(s.kcalLeft(on: nextDay, calendar: cal), 2500)
        s.targetKcal = nil
        XCTAssertNil(s.kcalLeft(on: sameDay, calendar: cal))
    }
}

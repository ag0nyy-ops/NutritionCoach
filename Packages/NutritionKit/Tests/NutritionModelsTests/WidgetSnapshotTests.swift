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
}

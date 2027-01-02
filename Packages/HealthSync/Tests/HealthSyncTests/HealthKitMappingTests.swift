#if canImport(HealthKit)
import XCTest
import HealthKit
@testable import HealthSync

/// Every HealthSync type must be a real HealthKit type with a unit HealthKit accepts for it. Runs on a Mac.
final class HealthKitMappingTests: XCTestCase {
    func test_everyNamedQuantityIsARealHealthKitType() {
        for q in HealthQuantity.catalog {
            XCTAssertNotNil(HealthKitBackend.quantityType(q), "\(q.identifier) isn't an HKQuantityTypeIdentifier")
        }
    }

    func test_everyUnitIsCompatibleWithItsType() {
        for q in HealthQuantity.catalog {
            guard let t = HealthKitBackend.quantityType(q) else { continue }
            XCTAssertTrue(t.is(compatibleWith: HealthKitBackend.unit(q)), "\(q) can't be stored in \(q.unit.rawValue)")
        }
    }

    func test_cumulativeFlagMatchesHealthKit() {
        for q in HealthQuantity.catalog {
            guard let t = HealthKitBackend.quantityType(q) else { continue }
            XCTAssertEqual(t.aggregationStyle == .cumulative, q.isCumulative, "\(q) aggregation")
        }
    }

    func test_sleepStageRawValuesMatchHealthKit() {
        XCTAssertEqual(SleepStage.inBed.rawValue, HKCategoryValueSleepAnalysis.inBed.rawValue)
        XCTAssertEqual(SleepStage.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue)
        XCTAssertEqual(SleepStage.awake.rawValue, HKCategoryValueSleepAnalysis.awake.rawValue)
        XCTAssertEqual(SleepStage.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue)
        XCTAssertEqual(SleepStage.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue)
        XCTAssertEqual(SleepStage.asleepREM.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue)
    }

    func test_workoutKindsRoundTrip() {
        for k in WorkoutKind.allCases {
            XCTAssertEqual(HealthKitBackend.kind(HealthKitBackend.activityType(k)), k)
        }
    }

    func test_foodNameTravelsAsHealthKitFoodType() {
        let hk = HealthKitBackend.hkMetadata([HealthSyncKey.foodName: "Celsius", HealthSyncKey.app: "liquid"])
        XCTAssertEqual(hk[HKMetadataKeyFoodType] as? String, "Celsius")
        XCTAssertNil(hk[HealthSyncKey.foodName])
        let back = HealthKitBackend.syncMetadata(hk)
        XCTAssertEqual(back[HealthSyncKey.foodName], "Celsius")
        XCTAssertEqual(back[HealthSyncKey.app], "liquid")
    }

    func test_everyStandardAccessTypeResolves() {
        for app in HealthApp.allCases {
            for t in HealthAccess.standard(for: app).all {
                XCTAssertNotNil(HealthKitBackend.sampleType(t), "\(app): \(t)")
            }
        }
    }
}
#endif

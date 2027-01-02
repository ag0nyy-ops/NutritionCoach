import XCTest
@testable import HealthSyncCore

final class SourceTagTests: XCTestCase {
    func test_tagCarriesAppEntryAndLegacyKey() {
        let m = SourceTag.metadata(app: .liquid, entryID: "abc", extra: [HealthSyncKey.foodName: "Celsius"])
        XCTAssertEqual(m[HealthSyncKey.app], "liquid")
        XCTAssertEqual(m[HealthSyncKey.entryID], "abc")
        XCTAssertEqual(m["LiquidEntryID"], "abc", "Liquid's own import filter and old data use this key")
        XCTAssertEqual(m[HealthSyncKey.foodName], "Celsius")
        XCTAssertNil(m["NutritionCoachEntryID"], "NutritionCoach must still import Liquid's drinks that carry calories")
    }

    func test_legacyKeysMatchWhatTheAppsWriteToday() {
        XCTAssertEqual(HealthApp.nutrition.legacyEntryKey, "NutritionCoachEntryID")
        XCTAssertEqual(HealthApp.liquid.legacyEntryKey, "LiquidEntryID")
    }

    func test_entryIDFromNewOrOldKey() {
        XCTAssertEqual(SourceTag.entryID(in: [HealthSyncKey.entryID: "new"]), "new")
        XCTAssertEqual(SourceTag.entryID(in: ["NutritionCoachEntryID": "old"]), "old")
        XCTAssertNil(SourceTag.entryID(in: ["HKWasUserEntered": "1"]))
    }

    func test_originPrefersTagThenLegacyKeyThenBundle() {
        XCTAssertEqual(HealthOrigin.of(metadata: [HealthSyncKey.app: "workout"], source: watchSource), .app(.workout))
        XCTAssertEqual(HealthOrigin.of(metadata: ["LiquidEntryID": "x"], source: nil), .app(.liquid))
        XCTAssertEqual(HealthOrigin.of(metadata: [:], source: workoutSource), .app(.workout), "old untagged workouts still count as the workout app's")
        XCTAssertEqual(HealthOrigin.of(metadata: [:], source: fitnessPal), .other(fitnessPal))
        XCTAssertEqual(HealthOrigin.of(metadata: [:], source: nil), .unknown)
        XCTAssertEqual(HealthOrigin.of(metadata: [HealthSyncKey.app: "nonsense"], source: fitnessPal), .other(fitnessPal))
    }

    func test_filters() {
        let liquid = HealthOrigin.app(.liquid), mfp = HealthOrigin.other(fitnessPal)
        XCTAssertTrue(SourceFilter.all.includes(liquid, reader: .liquid))
        XCTAssertFalse(SourceFilter.excludingOwn.includes(liquid, reader: .liquid))
        XCTAssertTrue(SourceFilter.excludingOwn.includes(liquid, reader: .nutrition))
        XCTAssertTrue(SourceFilter.excludingOwn.includes(mfp, reader: .nutrition))
        XCTAssertFalse(SourceFilter.excluding([.liquid]).includes(liquid, reader: .nutrition))
        XCTAssertTrue(SourceFilter.excluding([.liquid]).includes(mfp, reader: .nutrition))
        XCTAssertTrue(SourceFilter.only([.liquid]).includes(liquid, reader: .nutrition))
        XCTAssertFalse(SourceFilter.only([.liquid]).includes(mfp, reader: .nutrition))
        XCTAssertFalse(SourceFilter.outsideApps.includes(liquid, reader: .nutrition))
        XCTAssertTrue(SourceFilter.outsideApps.includes(mfp, reader: .nutrition))
    }

    func test_bundleIDLookup() {
        XCTAssertEqual(HealthApp.app(forBundleID: "com.jay.NutritionCoach"), .nutrition)
        XCTAssertEqual(HealthApp.app(forBundleID: "com.jay.SmartAlarmSpike.watchkitapp"), .alarm)
        XCTAssertNil(HealthApp.app(forBundleID: "com.apple.Health"))
    }

    func test_identifiersAreFullHealthKitNames() {
        for q in HealthQuantity.catalog {
            XCTAssertTrue(q.identifier.hasPrefix("HKQuantityTypeIdentifier"), q.identifier)
        }
        XCTAssertEqual(Set(HealthQuantity.catalog).count, HealthQuantity.catalog.count, "no duplicates")
        XCTAssertEqual(HealthQuantity(healthKitName: "DietaryVitaminC", unit: .milligram).identifier, "HKQuantityTypeIdentifierDietaryVitaminC")
    }
}

final class AccessTests: XCTestCase {
    func test_standardAccessMatchesTheApps() {
        let nutrition = HealthAccess.standard(for: .nutrition)
        XCTAssertTrue(nutrition.share.isSuperset(of: Set<HealthDataType>.quantities(HealthQuantity.macros)))
        XCTAssertTrue(nutrition.share.contains(.quantity(.bodyMass)))

        let liquid = HealthAccess.standard(for: .liquid)
        XCTAssertTrue(liquid.share.contains(.quantity(.water)))
        XCTAssertTrue(liquid.share.contains(.quantity(.caffeine)))
        XCTAssertFalse(liquid.share.contains(.quantity(.bodyMass)))

        let workout = HealthAccess.standard(for: .workout)
        XCTAssertTrue(workout.share.contains(.workout))
        XCTAssertTrue(workout.read.contains(.sleep))
        XCTAssertTrue(workout.read.contains(.quantity(.heartRateVariability)))

        let alarm = HealthAccess.standard(for: .alarm)
        XCTAssertEqual(alarm.share, [.workout])
        XCTAssertEqual(alarm.read, [.sleep, .quantity(.heartRate)])
    }

    func test_authorizationAsksOnceForTheWholeSet() async throws {
        let store = MockHealthStore(ownSource: liquidSource)
        let client = HealthClient(app: .liquid, backend: store)
        XCTAssertFalse(client.canWrite(.quantity(.water)))
        try await client.requestAuthorization()
        XCTAssertEqual(store.authorizationRequests, [HealthAccess.standard(for: .liquid)])
        XCTAssertTrue(client.canWrite(.quantity(.water)))
    }

    func test_extraAccessIsAddedOnTop() async throws {
        let store = MockHealthStore(ownSource: nutritionSource)
        let client = HealthClient(app: .nutrition, backend: store)
        try await client.requestAuthorization(adding: HealthAccess(read: [.workout]))
        XCTAssertTrue(store.authorizationRequests[0].read.contains(.workout))
        XCTAssertTrue(store.authorizationRequests[0].read.contains(.quantity(.bodyMass)))
    }

    func test_unavailableHealthIsANoOp() async throws {
        let (client, store) = makeClient(.liquid, available: false)
        try await client.requestAuthorization()
        try await client.log(DietaryEntry(name: "Water", date: at(9), amounts: [.water: 500]))
        XCTAssertTrue(store.authorizationRequests.isEmpty)
        XCTAssertTrue(store.allQuantities.isEmpty)
        let water = try await client.dietaryTotal(.water, on: at(9), calendar: chicago)
        XCTAssertEqual(water, 0)
        let night = try await client.lastNight(endingOn: at(9), calendar: chicago)
        XCTAssertNil(night)
    }
}

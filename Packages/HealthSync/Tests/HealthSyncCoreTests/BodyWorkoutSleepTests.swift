import XCTest
@testable import HealthSyncCore

final class BodyMassTests: XCTestCase {
    func test_saveReplaceAndRemoveAWeighIn() async throws {
        let (client, store) = makeClient(.nutrition)
        let id = try await client.saveBodyMass(kg: 84.2, at: at(7))
        try await client.saveBodyMass(kg: 84.0, at: at(7), id: id)
        XCTAssertEqual(store.allQuantities.map(\.value), [84.0])
        try await client.removeBodyMass(id: id)
        XCTAssertTrue(store.allQuantities.isEmpty)
    }

    func test_latestFromAnyoneOrFiltered() async throws {
        let (workout, store) = makeClient(.workout)
        store.seed([QuantitySample(quantity: .bodyMass, value: 83.5, start: at(7, day: -2))], source: scale)
        store.seed([QuantitySample(quantity: .bodyMass, value: 84.1, start: at(7, day: -1),
                                   metadata: SourceTag.metadata(app: .nutrition, entryID: "w1"))], source: nutritionSource)
        try await workout.saveBodyMass(kg: 84.4, at: at(6))

        let newest = try await workout.latestBodyMass()
        XCTAssertEqual(newest?.value, 84.4)
        let others = try await workout.latestBodyMass(sources: .excludingOwn)
        XCTAssertEqual(others?.value, 84.1)
        let scaleOnly = try await workout.latestBodyMass(sources: .outsideApps)
        XCTAssertEqual(scaleOnly?.value, 83.5)
    }

    func test_liquidCantWriteWeight() async throws {
        let (liquid, store) = makeClient(.liquid)
        try await liquid.saveBodyMass(kg: 84, at: at(7))
        XCTAssertTrue(store.allQuantities.isEmpty, "Liquid only reads weight")
    }

    func test_dailyAveragesForHRV() async throws {
        let (workout, store) = makeClient(.workout)
        store.seed([
            QuantitySample(quantity: .heartRateVariability, value: 40, start: at(2, day: -1)),
            QuantitySample(quantity: .heartRateVariability, value: 60, start: at(4, day: -1)),
            QuantitySample(quantity: .heartRateVariability, value: 55, start: at(3)),
            QuantitySample(quantity: .heartRateVariability, value: 99, start: at(3, day: -9)),   // outside the window
        ], source: watchSource)
        let days = try await workout.daily(.heartRateVariability, days: 7, endingOn: at(12), calendar: chicago)
        XCTAssertEqual(days.map(\.value), [50, 55])
        XCTAssertEqual(days.map(\.day), [chicago.startOfDay(for: at(2, day: -1)), day0])
    }

    func test_dailySumsForCumulativeTypes() {
        let s = [QuantitySample(quantity: .steps, value: 3000, start: at(9)), QuantitySample(quantity: .steps, value: 2000, start: at(17))]
        XCTAssertEqual(DayMath.daily(s, quantity: .steps, calendar: chicago).map(\.value), [5000])
    }

    func test_activeEnergyUsesHealthKitsMergedSum() async throws {
        let (nutrition, store) = makeClient(.nutrition)
        store.seed([QuantitySample(quantity: .activeEnergy, value: 220, start: at(10), end: at(11))], source: watchSource)
        let kcal = try await nutrition.activeEnergy(in: DayMath.day(containing: at(10), calendar: chicago))
        XCTAssertEqual(kcal, 220)
    }
}

final class WorkoutTests: XCTestCase {
    func test_saveTaggedStrengthWorkout() async throws {
        let (client, store) = makeClient(.workout)
        let w = WorkoutRecord(kind: .traditionalStrength, start: at(15), end: at(16.25), title: "Push + upper")
        try await client.save(w)
        let saved = try XCTUnwrap(store.allWorkouts.first)
        XCTAssertEqual(saved.kind, .traditionalStrength)
        XCTAssertEqual(saved.metadata[HealthSyncKey.title], "Push + upper")
        XCTAssertEqual(saved.metadata[HealthSyncKey.app], "workout")
        XCTAssertNil(saved.activeEnergyKcal, "the phone doesn't measure energy, so none is written")
    }

    func test_veryShortWorkoutIsStretchedToAMinute() async throws {
        let (client, store) = makeClient(.workout)
        try await client.save(WorkoutRecord(kind: .coreTraining, start: at(15), end: at(15)))
        XCTAssertEqual(store.allWorkouts.first?.duration, 60)
    }

    func test_resaveReplacesAndRemoveTakesItsEnergy() async throws {
        let (client, store) = makeClient(.workout)
        var w = WorkoutRecord(kind: .wrestling, start: at(15), end: at(17), activeEnergyKcal: 610)
        try await client.save(w)
        w.end = at(17.5)
        try await client.save(w)
        XCTAssertEqual(store.allWorkouts.count, 1)
        XCTAssertEqual(store.allQuantities.filter { $0.quantity == .activeEnergy }.count, 1)
        try await client.removeWorkout(id: w.id)
        XCTAssertTrue(store.allWorkouts.isEmpty)
        XCTAssertTrue(store.allQuantities.isEmpty)
    }

    func test_withoutWriteAccessItThrows() async throws {
        let (client, _) = makeClient(.workout, denied: [.workout])
        do {
            try await client.save(WorkoutRecord(kind: .running, start: at(6), end: at(7)))
            XCTFail("should throw")
        } catch let e as HealthSyncError {
            XCTAssertEqual(e, .notAuthorized(.workout))
        }
    }

    func test_energyIsDroppedWhenItCantBeWritten() async throws {
        let (client, store) = makeClient(.workout, denied: [.quantity(.activeEnergy)])
        try await client.save(WorkoutRecord(kind: .running, start: at(6), end: at(7), activeEnergyKcal: 400))
        XCTAssertEqual(store.allWorkouts.count, 1)
        XCTAssertNil(store.allWorkouts[0].activeEnergyKcal)
    }

    func test_readsFromEveryoneAndFilters() async throws {
        let (workout, store) = makeClient(.workout)
        store.seed(workouts: [WorkoutSample(kind: .running, start: at(6), end: at(6.5))], source: watchSource)
        store.seed(workouts: [WorkoutSample(kind: .traditionalStrength, start: at(15, day: -1), end: at(16, day: -1))], source: workoutSource)  // untagged, older build
        try await workout.save(WorkoutRecord(kind: .traditionalStrength, start: at(15), end: at(16)))
        let week = DayMath.lastDays(7, endingOn: at(12), calendar: chicago)
        let all = try await workout.workouts(in: week)
        XCTAssertEqual(all.map(\.kind), [.traditionalStrength, .running, .traditionalStrength])
        let outside = try await workout.workouts(in: week, sources: .outsideApps)
        XCTAssertEqual(outside.map(\.kind), [.running])
    }
}

final class SleepTests: XCTestCase {
    func seg(_ stage: SleepStage, _ from: Double, _ to: Double, day: Int = 0) -> SleepSample {
        SleepSample(stage: stage, start: at(from, day: day), end: at(to, day: day))
    }

    func test_unionCountsOverlapsOnce() {
        let a = (at(0), at(2)), b = (at(1), at(3)), c = (at(4), at(5))
        XCTAssertEqual(SleepMath.unionLength([a, b, c]), 4 * 3600)
        XCTAssertEqual(SleepMath.unionLength([]), 0)
    }

    func test_phoneAndWatchNightMerged() async throws {
        let (alarm, store) = makeClient(.alarm)
        // iPhone: in bed 22:30 to 6:30, asleep 23:00 to 6:00. Watch: staged 23:10 to 6:10.
        store.seed(sleep: [seg(.inBed, -1.5, 6.5), seg(.asleepUnspecified, -1, 6)], source: phoneSource)
        store.seed(sleep: [seg(.asleepCore, -0.83, 1), seg(.asleepDeep, 1, 2.5), seg(.asleepCore, 2.5, 4), seg(.awake, 4, 4.25),
                           seg(.asleepREM, 4.25, 6.17)], source: watchSource)
        let maybeNight = try await alarm.lastNight(endingOn: at(9), calendar: chicago)
        let night = try XCTUnwrap(maybeNight)
        XCTAssertEqual(night.asleep, 7.17 * 3600, accuracy: 1, "23:00 to 6:10, the watch's 15 min awake inside the phone's asleep span")
        XCTAssertEqual(night.inBed, 8 * 3600, accuracy: 1)
        XCTAssertEqual(night.deep, 1.5 * 3600, accuracy: 1)
        XCTAssertEqual(night.rem, 1.92 * 3600, accuracy: 1)
        XCTAssertEqual(night.awake, 0.25 * 3600, accuracy: 1)
        XCTAssertEqual(night.stageSource, watchSource)
        XCTAssertEqual(night.start, at(-1.5))
    }

    func test_stagesNeverAddTwoTrackers() throws {
        let watch = [seg(.asleepCore, 0, 3), seg(.asleepDeep, 3, 4)].map { var s = $0; s.source = watchSource; return s }
        let ring = [seg(.asleepCore, 0, 2)].map { var s = $0; s.source = SampleSource(bundleID: "com.ouraring.oura", name: "Oura"); return s }
        let night = try XCTUnwrap(SleepMath.summary(watch + ring))
        XCTAssertEqual(night.core, 3 * 3600)
        XCTAssertEqual(night.deep, 3600)
        XCTAssertEqual(night.stageSource, watchSource)
    }

    func test_napIsNotANight() {
        XCTAssertNil(SleepMath.summary([seg(.asleepUnspecified, 14, 14.4)]))
        XCTAssertNil(SleepMath.summary([]))
        let inBedOnly = SleepMath.summary([seg(.inBed, -2, 7)])
        XCTAssertNil(inBedOnly)
    }

    func test_nightWindow() {
        let w = SleepMath.nightWindow(endingOn: at(9), calendar: chicago)
        XCTAssertEqual(w.start, at(-6))
        XCTAssertEqual(w.end, at(9))
        XCTAssertEqual(SleepMath.nightWindow(endingOn: at(20), calendar: chicago).end, at(12))
    }

    func test_alarmCanWriteItsOwnSleepOnlyWhenAllowed() async throws {
        let (alarm, _) = makeClient(.alarm)
        do {
            try await alarm.saveSleep([SleepSegment(stage: .inBed, start: at(-1), end: at(6))])
            XCTFail("the standard alarm access doesn't share sleep")
        } catch let e as HealthSyncError {
            XCTAssertEqual(e, .notAuthorized(.sleep))
        }

        let store = MockHealthStore(ownSource: alarmSource)
        let withSleep = HealthClient(app: .alarm, access: HealthAccess.standard(for: .alarm).union(HealthAccess(share: [.sleep])), backend: store)
        store.grantAll(withSleep.access.share)
        let id = UUID()
        try await withSleep.saveSleep([SleepSegment(stage: .inBed, start: at(-1), end: at(6))], id: id)
        try await withSleep.saveSleep([SleepSegment(stage: .inBed, start: at(-0.5), end: at(6))], id: id)
        XCTAssertEqual(store.allSleep.count, 1)
        XCTAssertEqual(store.allSleep.first?.start, at(-0.5))
    }
}

final class ChangeTests: XCTestCase {
    func test_changesStreamFiresOnNewData() async throws {
        let (liquid, store) = makeClient(.liquid)
        let stream = liquid.changes(of: [.quantity(.bodyMass)])
        let first = Task { () -> HealthDataType? in
            for await t in stream { return t }
            return nil
        }
        await Task.yield()
        store.seed([QuantitySample(quantity: .bodyMass, value: 84, start: at(7))], source: scale)
        let got = await first.value
        XCTAssertEqual(got, .quantity(.bodyMass))
    }

    func test_backgroundDeliveryIsRecorded() async throws {
        let (workout, store) = makeClient(.workout)
        try await workout.enableBackgroundDelivery(for: [.sleep, .workout], frequency: .hourly)
        XCTAssertEqual(store.backgroundDelivery, [.sleep: .hourly, .workout: .hourly])
    }
}

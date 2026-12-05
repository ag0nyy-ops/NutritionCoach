import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

/// The coach floor must follow the profile and the weight at once, for every screen (Settings, Food, Summary, schedule),
/// not only after the Plan tab has been opened.
@MainActor final class CoachFloorTests: XCTestCase {
    private let keys = [SettingsKey.lastTrendKg, SettingsKey.profileSex, SettingsKey.profileBirth, SettingsKey.profileHeightCm,
                        SettingsKey.profileActivity, SettingsKey.aggressiveStart]
    private var saved: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for k in keys { if let v = SharedStore.defaults.object(forKey: k) { saved[k] = v }; SharedStore.defaults.removeObject(forKey: k) }
    }
    override func tearDown() {
        for k in keys { if let v = saved[k] { SharedStore.defaults.set(v, forKey: k) } else { SharedStore.defaults.removeObject(forKey: k) } }
        super.tearDown()
    }

    /// 6 ft male, age 30, moderately active.
    private func setProfile(heightCm: Double = 182.88) {
        let d = SharedStore.defaults
        d.set(BiologicalSex.male.rawValue, forKey: SettingsKey.profileSex)
        d.set(Date.now.addingTimeInterval(-30 * 365.25 * 86_400).timeIntervalSince1970, forKey: SettingsKey.profileBirth)
        d.set(heightCm, forKey: SettingsKey.profileHeightCm)
        d.set(ActivityLevel.moderate.rawValue, forKey: SettingsKey.profileActivity)
    }
    private func floor(forLb lb: Double, heightCm: Double = 182.88) -> Double {
        let bmr = ExpenditureSeed.bmr(sex: .male, weightKg: WeightUnit.lb.toKg(lb), heightCm: heightCm, age: EnergyProfile.load()!.age(on: .now))
        return StrategyLimits.coachFloor(bmr: bmr)
    }

    func testNoProfileMeansTheDefaultFloor() {
        XCTAssertEqual(StrategyStore.coachFloor, 1200)
        StrategyStore.lastTrendKg = 90                                            // a weight alone isn't enough
        XCTAssertEqual(StrategyStore.coachFloor, 1200)
    }

    func testFloorIsDerivedFromProfileAndWeightWithoutOpeningThePlan() {
        setProfile(); StrategyStore.lastTrendKg = WeightUnit.lb.toKg(200)
        let f = StrategyStore.coachFloor
        XCTAssertEqual(f, floor(forLb: 200)); XCTAssertGreaterThan(f, 1400); XCTAssertLessThan(f, 1460)    // 75% of a ~1,905 BMR, ~1,430
    }

    func testFloorFollowsWeightLossAndProfileEdits() {
        setProfile(); StrategyStore.lastTrendKg = WeightUnit.lb.toKg(200)
        let heavy = StrategyStore.coachFloor
        StrategyStore.lastTrendKg = WeightUnit.lb.toKg(170)
        XCTAssertEqual(StrategyStore.coachFloor, floor(forLb: 170)); XCTAssertLessThan(StrategyStore.coachFloor, heavy)
        SharedStore.defaults.set(193.04, forKey: SettingsKey.profileHeightCm)     // height corrected in Settings
        XCTAssertEqual(StrategyStore.coachFloor, floor(forLb: 170, heightCm: 193.04))
    }

    func testTypingBelowTheRealFloorInSettingsIsFlaggedAndStartsTheCounter() throws {
        setProfile(); StrategyStore.lastTrendKg = WeightUnit.lb.toKg(200)
        let c = try SharedStore.makeContainer(inMemory: true)
        // the floor here is ~1,430 (75% of BMR), so 1,350 is below it
        XCTAssertLessThan(1350, StrategyStore.coachFloor)
        let r = TargetWriter.writeManual(kcal: 1350, protein: 170, carbs: 100, fat: 40, coachFloor: StrategyStore.coachFloor, context: c.mainContext)
        XCTAssertEqual(r.level, .belowCoachFloor)
        XCTAssertNotNil(StrategyStore.aggressiveStart)
        let status = AggressiveMode.status(targetKcal: 1350, coachFloor: StrategyStore.coachFloor, startedOn: StrategyStore.aggressiveStart, today: .now)
        XCTAssertTrue(status.isOn)
    }

    func testTypingExactlyTheFloorAfterWeightLossIsNotAggressive() throws {
        setProfile(); StrategyStore.lastTrendKg = WeightUnit.lb.toKg(170)
        let c = try SharedStore.makeContainer(inMemory: true)
        let r = TargetWriter.writeManual(kcal: floor(forLb: 170), protein: 170, carbs: 100, fat: 40, coachFloor: StrategyStore.coachFloor, context: c.mainContext)
        XCTAssertEqual(r.level, .ok)
        XCTAssertNil(StrategyStore.aggressiveStart)
    }
}

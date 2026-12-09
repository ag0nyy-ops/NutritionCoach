import XCTest
import HealthKit
import SwiftData
import NutritionCore
@testable import NutritionModels

/// Logs saved before chloride, iodine and biotin existed (and before targets) must open unchanged, and the new nutrients must read as
/// "not listed", never 0. Nutrients live in the keyed maps (`FoodItem.micros`, `LogEntry.extras`), so adding one changes no store columns.
@MainActor final class MicronutrientStoreTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("micro-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func test_oldLogsSurviveAReopen_andNewNutrientsAreNil() throws {
        let url = dir.appendingPathComponent("old.store")
        let day = Calendar.current.startOfDay(for: .now)
        // 1. An "old" store: a USDA-style food with a few micros, an older custom food that kept sodium only in per100g,
        //    and an entry imported from Health with its own extras.
        do {
            let c = try SharedStore.makeContainer(at: url)
            let ctx = c.mainContext
            let spinach = FoodItem(name: "Spinach", source: .usda, per100g: Nutrition(kcal: 23, protein: 2.9, carbs: 3.6, fat: 0.4))
            spinach.micros = [Nutrient.magnesium.rawValue: 79, Nutrient.potassium.rawValue: 558, Nutrient.iron.rawValue: 2.7]
            var bar = Nutrition(kcal: 400, protein: 20, carbs: 40, fat: 15); bar.sodiumMg = 300
            let custom = FoodItem(name: "Old bar", per100g: bar)
            ctx.insert(spinach); ctx.insert(custom)
            ctx.insert(LogEntry(food: spinach, grams: 200, meal: .lunch, timestamp: day.addingTimeInterval(3600 * 12)))
            ctx.insert(LogEntry(food: custom, grams: 50, meal: .snacks, timestamp: day.addingTimeInterval(3600 * 15)))
            let drink = LogEntry(food: nil, grams: 0, meal: .snacks, timestamp: day.addingTimeInterval(3600 * 16))
            drink.quickAdd = Nutrition(kcal: 10, protein: 0, carbs: 2, fat: 0)
            drink.extras = [Nutrient.sodium.rawValue: 500, Nutrient.caffeine.rawValue: 150]
            drink.healthKey = "com.liquid|id:abc"; drink.title = "Electrolyte drink"
            ctx.insert(drink)
            try ctx.save()
        }
        // 2. Reopen the same file, as a new build would.
        let c = try SharedStore.makeContainer(at: url)
        let logs = try c.mainContext.fetch(FetchDescriptor<LogEntry>(sortBy: [SortDescriptor(\.timestamp)]))
        XCTAssertEqual(logs.count, 3)
        XCTAssertEqual(logs[0].panel[Nutrient.magnesium.rawValue] ?? -1, 158, accuracy: 1e-9)
        XCTAssertEqual(logs[0].panel[Nutrient.potassium.rawValue] ?? -1, 1116, accuracy: 1e-9)
        XCTAssertEqual(logs[1].panel[Nutrient.sodium.rawValue] ?? -1, 150, accuracy: 1e-9, "legacy per100g sodium still counts")
        XCTAssertEqual(logs[2].panel[Nutrient.caffeine.rawValue], 150)
        for e in logs {
            for n in [Nutrient.chloride, .iodine, .biotin, .vitaminK] { XCTAssertNil(e.panel[n.rawValue], "\(n) should be not listed, not 0") }
        }
        // 3. The day's board: logged nutrients count, unknown ones read "not logged" and are never called low.
        let sum = NutrientMath.sum(logs.map(\.panel))
        let rows = NutrientBoard.rows(NutrientBoardGroup.electrolytes.nutrients, amounts: sum.values, partial: sum.partial, targets: NutrientTargets.defaults)
        let byN = Dictionary(uniqueKeysWithValues: rows.map { ($0.nutrient, $0) })
        XCTAssertEqual(byN[.sodium]?.amount ?? -1, 650, accuracy: 1e-9)
        XCTAssertEqual(byN[.sodium]?.partial, true, "spinach doesn't list sodium")
        XCTAssertEqual(byN[.chloride]?.standing, .notLogged)
        XCTAssertFalse(NutrientBoard.furthestUnder(rows).contains { $0.nutrient == .chloride })
        withExtendedLifetime(c) {}
    }

    func test_targetOverridesRoundTrip_andAreBackedUp() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "micro-test-\(UUID().uuidString)"))
        XCTAssertEqual(NutrientTargetStore.targets(d)[.sodium], NutrientTargets.defaults[.sodium])
        NutrientTargetStore.set(.range(2000, 4000), for: .sodium, d)
        XCTAssertEqual(NutrientTargetStore.targets(d)[.sodium], .range(2000, 4000))
        NutrientTargetStore.set(NutrientTargets.defaults[.sodium], for: .sodium, d)
        XCTAssertNil(d.string(forKey: SettingsKey.nutrientTargets), "setting the default back drops the override")
        NutrientTargetStore.set(NutrientTarget(), for: .caffeine, d)
        XCTAssertNil(NutrientTargetStore.targets(d)[.caffeine], "an empty target clears it")
        NutrientTargetStore.resetAll(d)
        XCTAssertEqual(NutrientTargetStore.targets(d)[.caffeine], .atMost(400))
        XCTAssertTrue(BackupSettings.keys.contains(SettingsKey.nutrientTargets))
    }
}

final class MicronutrientHealthKitTests: XCTestCase {
    /// Each requested HealthKit type, and how many grams one of its units is.
    private let expected: [(Nutrient, String, Double)] = [
        (.sodium, "DietarySodium", 1e-3), (.potassium, "DietaryPotassium", 1e-3), (.magnesium, "DietaryMagnesium", 1e-3),
        (.calcium, "DietaryCalcium", 1e-3), (.phosphorus, "DietaryPhosphorus", 1e-3), (.chloride, "DietaryChloride", 1e-3),
        (.fiber, "DietaryFiber", 1), (.sugar, "DietarySugar", 1), (.caffeine, "DietaryCaffeine", 1e-3),
        (.iron, "DietaryIron", 1e-3), (.zinc, "DietaryZinc", 1e-3), (.copper, "DietaryCopper", 1e-3), (.manganese, "DietaryManganese", 1e-3),
        (.selenium, "DietarySelenium", 1e-6), (.iodine, "DietaryIodine", 1e-6),
        (.vitaminA, "DietaryVitaminA", 1e-6), (.vitaminC, "DietaryVitaminC", 1e-3), (.vitaminD, "DietaryVitaminD", 1e-6),
        (.vitaminE, "DietaryVitaminE", 1e-3), (.vitaminK, "DietaryVitaminK", 1e-6), (.thiamin, "DietaryThiamin", 1e-3),
        (.riboflavin, "DietaryRiboflavin", 1e-3), (.niacin, "DietaryNiacin", 1e-3), (.pantothenicAcid, "DietaryPantothenicAcid", 1e-3),
        (.vitaminB6, "DietaryVitaminB6", 1e-3), (.biotin, "DietaryBiotin", 1e-6), (.folate, "DietaryFolate", 1e-6),
        (.vitaminB12, "DietaryVitaminB12", 1e-6),
    ]

    func test_everyRequestedTypeMapsWithTheRightUnit() throws {
        for (n, id, gramsPerUnit) in expected {
            let t = try XCTUnwrap(HealthNutrition.type(for: n), "\(n) has no Health type")
            XCTAssertEqual(t.identifier, "HKQuantityTypeIdentifier" + id, "\(n)")
            let u = HealthNutrition.unit(for: n)
            XCTAssertTrue(t.is(compatibleWith: u), "\(n): \(u) isn't a unit Health takes for \(id)")
            XCTAssertEqual(HKQuantity(unit: u, doubleValue: 1).doubleValue(for: .gram()), gramsPerUnit, accuracy: gramsPerUnit * 1e-9, "\(n) unit")
            XCTAssertEqual(HealthNutrition.unitFor(t), u, "\(n): read back in a different unit")
            XCTAssertTrue(HealthNutrition.allTypes.contains(t), "\(n) isn't in the authorization request")
        }
    }

    func test_addedSugarStaysInTheApp() {
        XCTAssertNil(HealthNutrition.type(for: .addedSugar))
    }

    func test_newMineralsAndBiotinAreWrittenInTheirUnits() {
        let e = HealthFoodEntry(id: UUID(), name: "Multivitamin", date: .now, nutrition: Nutrition(kcal: 5, protein: 0, carbs: 1, fat: 0),
                                panel: [Nutrient.chloride.rawValue: 72, Nutrient.iodine.rawValue: 150, Nutrient.biotin.rawValue: 30])
        func value(_ id: String, _ u: HKUnit) -> Double? {
            HealthNutrition.samples(for: e).first { $0.quantityType.identifier == "HKQuantityTypeIdentifier" + id }?.quantity.doubleValue(for: u)
        }
        XCTAssertEqual(value("DietaryChloride", .gramUnit(with: .milli)) ?? 0, 72, accuracy: 1e-6)
        XCTAssertEqual(value("DietaryIodine", .gramUnit(with: .micro)) ?? 0, 150, accuracy: 1e-6)
        XCTAssertEqual(value("DietaryBiotin", .gramUnit(with: .micro)) ?? 0, 30, accuracy: 1e-6)
    }
}

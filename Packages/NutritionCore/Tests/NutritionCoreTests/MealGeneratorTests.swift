import XCTest
@testable import NutritionCore

final class MealGeneratorTests: XCTestCase {
    private func load(_ chain: String) throws -> ChainBuilderMenu {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data/chains/\(chain).json")
        return try ChainBuilderMenu(json: Data(contentsOf: url))
    }
    func test_roomHoldsBackLaterMealsAndCapsOneMeal() {
        let b = MealBudget(targetKcal: 2000, eatenKcal: 0, heldBackKcal: 1200)
        XCTAssertEqual(b.room, 800)                                   // 2000 - 1200 held back, under the 40% cap (800)
        XCTAssertEqual(MealBudget(targetKcal: 2000, eatenKcal: 0, heldBackKcal: 0).room, 800)   // cap alone
        XCTAssertEqual(MealBudget(targetKcal: 2000, eatenKcal: 1900, heldBackKcal: 0).room, 100)
        XCTAssertEqual(b.leftAfter(675), 1325)
    }
    func test_generatedBuildsFitEveryRoomAndDiffer() throws {
        for chain in ["subway", "chipotle"] {
            let m = try load(chain); var seen = Set<[String: Double]>()
            for room in [300.0, 500, 700, 800] {
                for seed in 0..<20 as Range<UInt64> {
                    let b = MealBudget(targetKcal: room / 0.4, eatenKcal: 0, heldBackKcal: 0)
                    var start = BuilderState(); start.sizeFactor = chain == "subway" ? 1 : 1
                    guard let s = MealGenerator.generate(menu: m, from: start, budget: b, seed: seed) else { continue }
                    XCTAssertLessThanOrEqual(s.total(in: m).kcal, b.room + 0.001, "\(chain) room \(room) seed \(seed)")
                    XCTAssertFalse(s.amounts.isEmpty); seen.insert(s.amounts)
                }
            }
            XCTAssertGreaterThan(seen.count, 5, "\(chain): Try another should vary")
        }
    }
    func test_noRoomMeansNoMeal() throws {
        XCTAssertNil(MealGenerator.generate(menu: try load("subway"), from: BuilderState(), budget: MealBudget(targetKcal: 2000, eatenKcal: 1900, heldBackKcal: 0), seed: 1))
    }
    func test_fitItDropsTheCheapestRegretAndSaysFits() throws {
        let m = try load("chipotle"); var s = BuilderState()
        for (g, n) in [("protein", "Chicken"), ("toppings", "Queso Blanco (entree)"), ("toppings", "Sour Cream")] {
            let grp = m.groups.first { $0.name == g }!; s.add(grp.components.first { $0.name == n }!, in: grp)
        }
        // 180 + 120 + 110 = 410; room 330 -> over by 80. Sour cream (110 kcal, 2 g protein) fits and costs the least protein; the chicken would cost far more
        let b = MealBudget(targetKcal: 825, eatenKcal: 0, heldBackKcal: 0)
        let f = try XCTUnwrap(MealGenerator.fitSuggestion(menu: m, state: s, budget: b))
        XCTAssertEqual(f.component.name, "Sour Cream"); XCTAssertTrue(f.fits); XCTAssertEqual(f.text, "drop the sour cream: −110 kcal, fits")
        XCTAssertNil(MealGenerator.fitSuggestion(menu: m, state: s, budget: MealBudget(targetKcal: 5000, eatenKcal: 0, heldBackKcal: 0)))
    }
}

final class NutrientLimitTests: XCTestCase {
    func test_closestToItsCeilingComesFirstAndWarnsFromEightyPercent() {
        let s = LimitWatch.statuses(amounts: ["sodium": 1900, "saturatedFat": 21, "vitaminC": 100], partial: ["sodium"], targets: [:])
        XCTAssertEqual(s[0].limit.nutrient, .saturatedFat); XCTAssertEqual(s[0].level, .over)
        XCTAssertEqual(s[1].limit.nutrient, .sodium); XCTAssertEqual(s[1].level, .close); XCTAssertTrue(s[1].partial)   // 1900 / 2300 = 83%
        XCTAssertEqual(s[2].level, .fine); XCTAssertEqual(s.last?.level, .notLogged)
        XCTAssertNotNil(s[1].advice); XCTAssertNil(s[2].advice)
        XCTAssertNil(NutrientLimits.table[.potassium], "no invented ceiling")
        // upper levels that only cover supplements or added forms aren't checked against food totals
        for n in [Nutrient.magnesium, .niacin, .folate, .vitaminE, .vitaminA] { XCTAssertNil(NutrientLimits.table[n], n.rawValue) }
        // 14 to 18 until 19, adult values after; unknown age counts as the younger group
        XCTAssertEqual(NutrientLimits.limit(for: .zinc, targets: [:])?.ceiling, 34)
        XCTAssertEqual(NutrientLimits.limit(for: .zinc, targets: [:], age: 18.7)?.ceiling, 34)
        XCTAssertEqual(NutrientLimits.limit(for: .zinc, targets: [:], age: 19.1)?.ceiling, 40)
        XCTAssertEqual(NutrientLimits.limit(for: .calcium, targets: [:], age: 19.1)?.ceiling, 2500)
    }
    func test_yourOwnCeilingWinsAndHeadroomIsWhatsLeft() {
        let t: [Nutrient: NutrientTarget] = [.sodium: .atMost(1500)]
        XCTAssertEqual(NutrientLimits.limit(for: .sodium, targets: t)?.ceiling, 1500)
        XCTAssertEqual(LimitWatch.headroom(amounts: ["sodium": 1000], targets: t)["sodium"], 500)
        XCTAssertEqual(LimitWatch.headroom(amounts: [:], targets: [:])["saturatedFat"], 20)
    }
    func test_theGeneratorStaysUnderASodiumCeilingAndFitItNamesTheReason() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data/chains/subway.json")
        let m = try ChainBuilderMenu(json: Data(contentsOf: url))
        var b = MealBudget(targetKcal: 2500, eatenKcal: 0, heldBackKcal: 0)
        b.headroom = ["sodium": 900]
        for seed in 0..<15 as Range<UInt64> {
            guard let s = MealGenerator.generate(menu: m, from: BuilderState(), budget: b, seed: seed) else { continue }
            XCTAssertLessThanOrEqual(s.total(in: m).sodiumMg, 900.001, "seed \(seed)")
        }
        var s = BuilderState()
        for (g, n) in [("proteins", "Pastrami"), ("cheese", "American")] { let grp = m.groups.first { $0.name == g }!; s.add(grp.components.first { $0.name == n }!, in: grp) }
        let f = try XCTUnwrap(MealGenerator.fitSuggestion(menu: m, state: s, budget: b))
        XCTAssertTrue(f.fits)
    }
}

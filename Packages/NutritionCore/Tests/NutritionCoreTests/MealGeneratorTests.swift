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

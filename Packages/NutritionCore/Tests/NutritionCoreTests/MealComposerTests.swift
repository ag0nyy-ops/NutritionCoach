import XCTest
@testable import NutritionCore

final class MealComposerTests: XCTestCase {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private func templates() throws -> [RecipeTemplate] { try RecipeTemplate.load(Data(contentsOf: root.appendingPathComponent("data/meal-recipes.json"))) }

    /// A made-up database where everything is 150 kcal, 10 g protein, 100 g.
    private func fake(_ ing: RecipeTemplate.Ingredient) -> ResolvedFood? {
        ResolvedFood(candidate: FoodCandidate(name: ing.label, source: .usda, per100g: Nutrition(kcal: 150, protein: 10, carbs: 15, fat: 5, sodiumMg: 100, satFat: 1), servingGrams: 100, servingLabel: "100 g"))
    }
    func test_everyModeHasRecipesAndTheyScaleToTheRoom() throws {
        let t = try templates()
        for meal in ["breakfast", "lunch", "dinner", "snacks"] {
            XCTAssertGreaterThanOrEqual(t.filter { $0.meal == meal }.count, 100, meal)
            for mode in [MealMode.lots, .little, .instant] {
                for seed in 0..<6 as Range<UInt64> {
                    let b = MealBudget(targetKcal: 2000, eatenKcal: 0, heldBackKcal: 0).sized(for: meal, breakfastLogged: false)
                    let m = try XCTUnwrap(MealComposer.compose(mode: mode, meal: meal, templates: t, budget: b, seed: seed, resolve: fake), "\(meal) \(mode) \(seed)")
                    XCTAssertLessThanOrEqual(m.total.kcal, b.room); XCTAssertFalse(m.steps.isEmpty)
                }
            }
        }
        XCTAssertNil(MealComposer.compose(mode: .instant, meal: "lunch", templates: t, budget: MealBudget(targetKcal: 2000, eatenKcal: 1950, heldBackKcal: 0), seed: 1, resolve: fake))
    }
    func test_mealSizes() {
        let b = MealBudget(targetKcal: 2000, eatenKcal: 0, heldBackKcal: 0)
        XCTAssertEqual(b.sized(for: "breakfast", breakfastLogged: false).room, 400)
        XCTAssertEqual(b.sized(for: "lunch", breakfastLogged: true).room, 600)
        XCTAssertEqual(b.sized(for: "lunch", breakfastLogged: false).room, 800)
        XCTAssertEqual(b.sized(for: "snacks", breakfastLogged: true).room, 200)
        var d = MealBudget(targetKcal: 2000, eatenKcal: 1000, heldBackKcal: 200)
        XCTAssertEqual(d.sized(for: "dinner", breakfastLogged: true).room, 800)   // everything left except the snacks' 10%
        d.eatenKcal = 600; XCTAssertEqual(d.sized(for: "dinner", breakfastLogged: true).room, 1100)
    }
    func test_anIngredientThatDoesNotResolveSkipsTheRecipeAndSodiumCeilingsHold() throws {
        let t = try templates()
        var b = MealBudget(targetKcal: 2000, eatenKcal: 0, heldBackKcal: 0); b.headroom = ["sodium": 150]
        for seed in 0..<6 as Range<UInt64> {
            if let m = MealComposer.compose(mode: .little, meal: "lunch", templates: t, budget: b, seed: seed, resolve: fake) { XCTAssertLessThanOrEqual(m.total.sodiumMg, 150.001) }
        }
        XCTAssertNil(MealComposer.compose(mode: .little, meal: "lunch", templates: t, budget: MealBudget(targetKcal: 2000, eatenKcal: 0, heldBackKcal: 0), seed: 1, resolve: { _ in nil }))
    }
    func test_fastFoodPicksFromAnyChainsMenuWithinTheRoom() throws {
        for chain in ["mcdonalds", "wendys", "tacobell", "chickfila", "whataburger"] {
            let m = try ChainBuilderMenu(json: Data(contentsOf: root.appendingPathComponent("data/chains/\(chain).json")))
            let b = MealBudget(targetKcal: 2200, eatenKcal: 0, heldBackKcal: 0)
            let g = try XCTUnwrap(FastFoodComposer.compose(menu: m, meal: "lunch", budget: b, seed: 3), chain)
            XCTAssertLessThanOrEqual(g.total.kcal, b.room); XCTAssertEqual(g.parts.first?.candidate.brand, m.chain)
        }
    }
}

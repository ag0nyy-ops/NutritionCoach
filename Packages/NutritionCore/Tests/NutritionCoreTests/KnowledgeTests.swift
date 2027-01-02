import XCTest
@testable import NutritionCore

final class KnowledgeTests: XCTestCase {
    func test_theListLoads() {
        XCTAssertGreaterThan(TopFood.all.count, 40)
        XCTAssertEqual(Set(TopFood.all.map(\.key)).count, TopFood.all.count)
    }

    func test_topFiveRespectsWhatYouCantEat() {
        func fake(_ key: String) -> FoodCandidate? {
            var c = FoodCandidate(name: key, source: .usda, per100g: Nutrition(kcal: 100, protein: 10, carbs: 0, fat: 0))
            c.micros["iron"] = 1
            return c
        }
        let all = TopFood.best(.protein, find: fake)
        XCTAssertEqual(all.count, 5)
        XCTAssertGreaterThanOrEqual(all[0].amount, all[4].amount)
        let vegan = TopFood.best(.protein, profile: ScoreProfile(tags: ["vegan"]), find: fake)
        XCTAssertFalse(vegan.contains { $0.food.name.contains("Chicken") || $0.food.name.contains("Cottage") })
        XCTAssertFalse(TopFood.best(.protein, profile: ScoreProfile(words: ["cottage"]), find: fake).contains { $0.food.name.contains("Cottage") })
    }

    func test_digestRanksWhatYouEatMost() {
        let d = KnowledgeDigest([.init(name: "Soda", times: 5, score: 10, ingredients: ["hfcs", "caramel-color"]),
                                 .init(name: "Bacon", times: 1, score: 26, ingredients: ["salt", "sodium-nitrite"]),
                                 .init(name: "Apple", times: 4, score: 93, ingredients: [])])
        XCTAssertEqual(d.watch.first?.id, "sugar")
        XCTAssertTrue(d.watch.contains { $0.id == "sodium-nitrite" })
        XCTAssertEqual(d.good.map(\.name), ["Apple"])
    }
}

import XCTest
@testable import NutritionCore

/// Describe-your-food: the model (or the rule parser) gives words; the database gives numbers. "1 serving of fries" once came out at 740 kcal.
final class DescribePortionTests: XCTestCase {
    private func item(_ s: String) -> ParsedFoodItem { DescribeParser.parse(s)[0] }
    private func generic(_ key: String) throws -> FoodCandidate { try XCTUnwrap(SearchFixture.index.food(key: key)) }
    private func combo(_ name: String, brand: String, kcal: Double) -> FoodCandidate {
        var c = FoodCandidate(name: name, brand: brand, externalID: "ms\(name.count)", source: .restaurant,
                              per100g: Nutrition(kcal: kcal, protein: 20, carbs: 80, fat: 35), servingLabel: "1 item")
        c.kind = .restaurant
        return c
    }

    func test_parsing() {
        XCTAssertEqual(item("1 serving of fries"), ParsedFoodItem(query: "fries", quantity: 1, unit: .serving))
        XCTAssertEqual(item("medium mcdonalds fries"), ParsedFoodItem(query: "mcdonalds fries", quantity: 1, size: .medium))
        XCTAssertEqual(item("2 eggs"), ParsedFoodItem(query: "eggs", quantity: 2))
        XCTAssertEqual(item("2 large eggs"), ParsedFoodItem(query: "eggs", quantity: 2, size: .large))
        XCTAssertEqual(item("a kids fries"), ParsedFoodItem(query: "fries", quantity: 1, size: .kids))
        XCTAssertNil(PortionSize.named(in: "mediterranean salad"))
        XCTAssertEqual(item("large").query, "large")                            // a size word alone stays the food
    }

    func test_plainFriesBeatCombos() throws {
        let fries = try generic("usda:2709461")                                   // Potato, french fries, fast food
        let pool = [combo("Veggie Burger w/ French Fries", brand: "Friendly's", kcal: 760), combo("Chili Cheese Fries, Regular", brand: "Steak 'n Shake", kcal: 760), fries]
        let ranked = DescribeMatching.rerank(pool, for: item("1 serving of fries"))
        XCTAssertEqual(ranked.first?.name, fries.name)
        let (g, est) = DescribeResolver.grams(for: item("1 serving of fries"), matched: ranked[0])
        XCTAssertEqual(g, 110, accuracy: 0.5); XCTAssertFalse(est)                // USDA's own default portion
        XCTAssertLessThan(fries.per100g.forGrams(g).kcal, 400)
    }

    func test_sizes() throws {
        let fries = try generic("usda:2709461")
        XCTAssertEqual(DescribeResolver.grams(for: item("large fries"), matched: fries).grams, 180, accuracy: 0.5)
        XCTAssertEqual(DescribeResolver.grams(for: item("medium mcdonalds fries"), matched: fries).grams, 145, accuracy: 0.5)
        XCTAssertEqual(DescribeResolver.grams(for: item("kids fries"), matched: fries).grams, 70, accuracy: 0.5)
        let eggs = try generic("usda:171287")                                     // Egg, whole, raw, fresh: small 38, medium 44, large 50, extra large 56
        XCTAssertEqual(DescribeResolver.grams(for: item("2 large eggs"), matched: eggs).grams, 100, accuracy: 0.5)
        XCTAssertEqual(DescribeResolver.grams(for: item("1 extra large egg"), matched: eggs).grams, 56, accuracy: 0.5)
    }

    func test_namedChainKeepsItsItem() {
        let pool = [combo("French Fries, Medium", brand: "McDonald's", kcal: 320), combo("French Fries, Large", brand: "McDonald's", kcal: 320),
                    combo("Big Breakfast with Hotcakes", brand: "McDonald's", kcal: 250)]
        let ranked = DescribeMatching.rerank(pool.reversed(), for: item("medium mcdonalds fries"))
        XCTAssertEqual(ranked.first?.name, "French Fries, Medium")
    }

    func test_bigPortionIsFlagged() {
        XCTAssertTrue(DescribeMatching.needsCheck(kcal: 760, item: item("1 serving of fries")))
        XCTAssertFalse(DescribeMatching.needsCheck(kcal: 340, item: item("1 serving of fries")))
        XCTAssertFalse(DescribeMatching.needsCheck(kcal: 900, item: item("3 slices of pizza")))
    }
}

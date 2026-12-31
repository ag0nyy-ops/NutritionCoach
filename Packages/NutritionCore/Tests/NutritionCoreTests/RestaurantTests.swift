import XCTest
@testable import NutritionCore

/// Chain-first logging from the bundled menus: chain, category, item, sizes together; items with no published weight are counted per item.
final class RestaurantTests: XCTestCase {
    private var index: LocalFoodIndex { SearchFixture.index }
    private var engine: FoodSearchEngine { FoodSearchEngine(index: index) }

    func test_chainsCategoriesAndItems() throws {
        XCTAssertGreaterThanOrEqual(index.chains.count, 90)
        for chain in ["McDonald's", "Starbucks", "Chipotle", "Chick-fil-A", "Domino's", "Subway", "Taco Bell"] { XCTAssertTrue(index.chains.contains(chain), chain) }
        let categories = index.menuCategories(chain: "McDonald's").map(\.name)
        for c in ["Burgers", "Fried Potatoes", "Beverages"] { XCTAssertTrue(categories.contains(c), c) }
        // sizes of one item are one row with variants
        let fries = try XCTUnwrap(index.menuItems(chain: "McDonald's", category: "Fried Potatoes").first { $0.name == "French Fries" })
        XCTAssertEqual(Set(fries.sizes.map(\.label)), ["Small", "Medium", "Large", "Kids"])
        let kcal = Dictionary(uniqueKeysWithValues: fries.sizes.compactMap { s in index.food(key: s.key).map { (s.label, $0.perServing.kcal) } })
        XCTAssertEqual(kcal, ["Small": 230, "Medium": 340, "Large": 510, "Kids": 110])
        // an item with no sizes is one row with one unnamed size
        let burgers = index.menuItems(chain: "McDonald's", category: "Burgers")
        XCTAssertEqual(burgers.first { $0.name == "Big Mac" }?.sizes.count, 1)
    }

    func test_anItemWithNoPublishedWeightIsCountedPerItem() throws {
        let item = try XCTUnwrap(index.menuItems(chain: "McDonald's", category: "Burgers").first { $0.name == "Quarter Pounder w/ Cheese" })
        let food = try XCTUnwrap(index.food(key: item.sizes[0].key))
        XCTAssertEqual(food.source, .restaurant); XCTAssertEqual(food.brand, "McDonald's")
        XCTAssertEqual(food.servingLabel, "1 burger"); XCTAssertTrue(food.isWeightless)
        XCTAssertEqual(food.defaultPortion, Portion(.servings, 1))
        XCTAssertEqual(food.perServing.kcal, 530, accuracy: 1e-9); XCTAssertEqual(food.perServing.protein, 31, accuracy: 1e-9)   // as McDonald's published it
        // two of them is twice the item, through the same per-gram math
        let two = try XCTUnwrap(QuantityQuery.parse("2 quarter pounders").flatMap { ServingResolver.apply($0, to: food.resolvedServing) })
        XCTAssertEqual(food.per100g.forGrams(two.grams).kcal, 1060, accuracy: 1e-9)
        XCTAssertEqual(food.serving.amountText(2), "2 burgers")
    }

    func test_anItemWithAWeightKeepsIt() throws {
        let hit = try XCTUnwrap(engine.local("starbucks chocolate croissant").ranked.first)
        let food = try XCTUnwrap(engine.food(for: hit))
        XCTAssertEqual(food.brand, "Starbucks"); XCTAssertFalse(food.isWeightless)
        XCTAssertEqual(food.servingGrams, 80); XCTAssertEqual(food.servingLabel, "1 serving (80 g)")
        XCTAssertEqual(food.perServing.kcal, 340, accuracy: 1)
    }

    func test_chainLedSearchFindsMenuItemsAndSizes() {
        let e = engine
        XCTAssertEqual(e.local("mcdonalds quarter pounder with cheese").ranked.first?.row.brand, "McDonald's")
        XCTAssertEqual(e.local("mcdonalds large fries").ranked.first?.row.name, "French Fries, Large")
        XCTAssertEqual(e.local("dunkin glazed donut").ranked.first?.row.name, "Glazed Donut")
        XCTAssertEqual(e.parse("panera broccoli cheddar soup").intent, .restaurant(chain: "Panera Bread"))
        XCTAssertEqual(e.local("baconator").ranked.first?.row.brand, "Wendy's", "an item name alone finds its chain")
    }

    func test_sizesOfOneItemStayTogetherSmallestFirst() throws {
        // Jay's report: Dairy Queen had no Snickers Blizzard, and the Large Blizzards sat apart from the other sizes
        let blizzards = index.menuItems(chain: "Dairy Queen", category: "Blizzard Treats")
        let snickers = try XCTUnwrap(blizzards.first { $0.name == "Snickers Blizzard" })
        XCTAssertEqual(snickers.sizes.map(\.label), ["Mini", "Small", "Medium", "Large"])
        XCTAssertFalse(blizzards.contains { $0.name.hasSuffix(", Large") }, "a Large never stands alone as its own item")
        XCTAssertEqual(LocalFoodIndex.sizeRank("12 fl oz cup") < LocalFoodIndex.sizeRank("22 fl oz cup"), true)
    }

    func test_menuDataIsAttributed() {
        XCTAssertTrue(index.sources.contains { $0.name.contains("MenuStat") && $0.detail.contains("2018") })
        XCTAssertTrue(index.sources.contains { $0.name.contains("chains' own") })
        XCTAssertFalse(index.sources.contains { $0.name.contains("Open Food Facts") })
    }
}

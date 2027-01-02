import XCTest
@testable import NutritionCore

final class BurgerEditTests: XCTestCase {
    private func load(_ chain: String) throws -> ChainBuilderMenu {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data/chains/\(chain).json")
        return try ChainBuilderMenu(json: Data(contentsOf: url))
    }
    func test_hamburgerWithAnIngredientListLosesAndGainsPieces() throws {
        let m = try load("mcdonalds")
        var e = try XCTUnwrap(BurgerEdit(menu: m, itemName: "Hamburger"))
        XCTAssertTrue(e.hasIngredientList); XCTAssertEqual(e.total.kcal, 250); XCTAssertFalse(e.isChanged)
        let ketchup = try XCTUnwrap(e.pool.first { $0.name == "Ketchup" })
        e.set(ketchup, to: 0)
        XCTAssertEqual(e.total.kcal, 240); XCTAssertEqual(e.changes, ["No ketchup"])
        let patty = try XCTUnwrap(e.pool.first { $0.name.hasPrefix("100% Beef Patty") })
        e.step(patty, by: 1)
        XCTAssertEqual(e.total.kcal, 240 + 90)
    }
    func test_doubleQuarterPounderHasNoListSoItTakesExtrasOnly() throws {
        let m = try load("mcdonalds")
        var e = try XCTUnwrap(BurgerEdit(menu: m, itemName: "Double Quarter Pounder with Cheese"))
        XCTAssertFalse(e.hasIngredientList); XCTAssertEqual(e.total.kcal, 740); XCTAssertTrue(e.defaults.isEmpty)
        let cheese = try XCTUnwrap(e.pool.first { $0.name.contains("Cheese") })
        e.step(cheese, by: 1); XCTAssertGreaterThan(e.total.kcal, 740)
    }
    func test_receiptLinesApplyModsAndReportWhatTheyCouldNotMatch() throws {
        let m = try load("mcdonalds")
        var e = try XCTUnwrap(BurgerEdit(menu: m, itemName: "Hamburger"))
        let r = e.apply(receiptLines: ["Hamburger", "NO PICKLE", "No Onions", "+ KETCHUP", "EXTRA UNICORN", "TOTAL 3.99"])
        XCTAssertEqual(r.applied, ["No pickle slices", "No onions (chopped)", "+ ketchup"])
        XCTAssertEqual(r.unmatched, ["EXTRA UNICORN"])
        XCTAssertEqual(e.amount(of: try XCTUnwrap(e.pool.first { $0.name == "Ketchup" })), 2)
    }
    func test_unknownItemFallsBackToTheNumbersItWasGiven() throws {
        let m = try load("mcdonalds")
        XCTAssertNil(BurgerEdit(menu: m, itemName: "Nonexistent"))
        XCTAssertEqual(BurgerEdit(menu: m, itemName: "Nonexistent", fallback: Nutrition(kcal: 600, protein: 30, carbs: 40, fat: 30))?.total.kcal, 600)
    }
}

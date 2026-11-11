import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

/// Logging a food you have eaten before is ONE action (the + on its Recents row): same amount, same raw/cooked state, chosen meal and day.
@MainActor final class RepeatLoggingTests: XCTestCase {
    private func setup() throws -> (ModelContainer, ModelContext, FoodItem) {
        let c = try SharedStore.makeContainer(inMemory: true)
        let f = FoodItem(name: "Chicken Breast, raw", source: .usda, per100g: Nutrition(kcal: 120, protein: 22.5, carbs: 0, fat: 2.6))
        f.cookedYield = 0.75; f.state = .raw
        c.mainContext.insert(f)
        return (c, c.mainContext, f)
    }

    func testTheNextLogUsesTheLastAmountInOneCall() throws {
        let (c, ctx, f) = try setup(); withExtendedLifetime(c) {}
        let first = FoodRepository.log(food: f, grams: Portion(.ounces, 8).grams(servingGrams: 100), prep: .raw, unit: .ounces, amount: 8, meal: .lunch, context: ctx)
        XCTAssertEqual(f.useCount, 1); XCTAssertNotNil(f.lastUsed)                       // it is now in Recents, most recent first
        let again = FoodRepository.logAgain(f, meal: .dinner, context: ctx)
        XCTAssertEqual(again.unit, .ounces); XCTAssertEqual(again.amount, 8); XCTAssertEqual(again.grams, first.grams, accuracy: 1e-9)
        XCTAssertEqual(again.prep, .raw); XCTAssertEqual(again.meal, .dinner)
        XCTAssertEqual(again.nutrition.kcal, first.nutrition.kcal, accuracy: 1e-9)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<LogEntry>()).count, 2)               // exactly one new entry per tap
        XCTAssertEqual(f.useCount, 2)
    }

    func testLoggingAgainForAnotherDayLandsOnThatDay() throws {
        let (c, ctx, f) = try setup(); withExtendedLifetime(c) {}
        FoodRepository.log(food: f, grams: 100, unit: .grams, amount: 100, meal: .lunch, context: ctx)
        let cal = Calendar.current
        let yesterday = cal.startOfDay(for: cal.date(byAdding: .day, value: -1, to: .now)!)
        let e = FoodRepository.logAgain(f, meal: .breakfast, day: yesterday, context: ctx)
        XCTAssertEqual(e.day, yesterday); XCTAssertEqual(e.meal, .breakfast)
    }

    func testAFoodNeverLoggedBeforeDefaultsToOneServing() throws {
        let (c, ctx, f) = try setup(); withExtendedLifetime(c) {}
        f.servingGrams = 56; f.servingLabel = "2 oz (56 g)"
        let e = FoodRepository.logAgain(f, meal: .snacks, context: ctx)
        XCTAssertEqual(e.unit, .servings); XCTAssertEqual(e.amount, 1); XCTAssertEqual(e.grams, 56, accuracy: 1e-9)
    }
}

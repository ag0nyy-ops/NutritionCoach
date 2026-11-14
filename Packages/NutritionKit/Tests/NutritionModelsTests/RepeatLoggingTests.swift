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

    func testLogAgainReusesTheServingYouPickedLastTime() throws {
        let (c, ctx, f) = try setup(); withExtendedLifetime(c) {}
        f.servingGrams = 44; f.servingLabel = "1 medium (44 g)"; f.state = .none
        // you pick "large" in the unit picker and log 2 of them: that becomes the food's serving
        let large = Serving(quantity: 1, unit: "large", grams: 50)
        FoodRepository.useServing(large, for: f)
        FoodRepository.log(food: f, grams: 100, servings: 2, unit: .servings, amount: 2, meal: .breakfast, context: ctx)
        let again = FoodRepository.logAgain(f, meal: .breakfast, context: ctx)
        XCTAssertEqual(f.servingLabel, "1 large (50 g)")
        XCTAssertEqual(again.unit, .servings); XCTAssertEqual(again.amount, 2); XCTAssertEqual(again.grams, 100, accuracy: 1e-9)
        XCTAssertEqual(FoodRepository.candidate(f).serving, large)
    }

    func testAnAmountTypedInTheSearchIsLoggedAgainstTheResolvedServing() throws {
        let (c, ctx, f) = try setup(); withExtendedLifetime(c) {}
        f.servingGrams = 50; f.servingLabel = "1 egg (50 g)"; f.state = .none
        let two = try XCTUnwrap(ServingResolver.apply(try XCTUnwrap(QuantityQuery.parse("2 eggs")), to: FoodRepository.candidate(f).resolvedServing))
        let e = FoodRepository.log(f, quantity: two, meal: .breakfast, context: ctx)
        XCTAssertEqual(e.unit, .servings); XCTAssertEqual(e.amount, 2); XCTAssertEqual(e.grams, 100, accuracy: 1e-9)
        XCTAssertEqual(e.nutrition.kcal, 120, accuracy: 1e-9)                                             // 120 kcal per 100 g
        let oz = try XCTUnwrap(ServingResolver.apply(try XCTUnwrap(QuantityQuery.parse("6 oz chicken breast")), to: FoodRepository.candidate(f).resolvedServing))
        let e2 = FoodRepository.log(f, quantity: oz, meal: .lunch, context: ctx)
        XCTAssertEqual(e2.unit, .ounces); XCTAssertEqual(e2.amount, 6); XCTAssertEqual(e2.grams, 6 * Mass.gramsPerOunce, accuracy: 1e-9)
        XCTAssertEqual(FoodRepository.logAgain(f, meal: .dinner, context: ctx).grams, e2.grams, accuracy: 1e-9)   // and again: the last amount
    }
}

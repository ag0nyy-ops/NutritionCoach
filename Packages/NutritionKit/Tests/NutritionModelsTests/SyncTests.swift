import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

/// The records Mac sync moves: a store's items applied to an empty store give back exactly the same items (same bytes, so the same
/// hashes on both devices), and edits and deletes carry over without breaking food links.
@MainActor
final class SyncTests: XCTestCase {
    private func store() throws -> (ModelContext, UserDefaults) {
        let container = try SharedStore.makeContainer(inMemory: true)
        let suite = "sync-test-\(UUID().uuidString)"
        return (ModelContext(container), UserDefaults(suiteName: suite)!)
    }

    func test_itemsRoundTripByteForByte() throws {
        let (a, da) = try store()
        da.set("kg", forKey: SettingsKey.weightUnit)
        let food = FoodItem(name: "Oats", per100g: Nutrition(kcal: 389, protein: 17, carbs: 66, fat: 7), servingGrams: 40, servingLabel: "1/2 cup")
        a.insert(food)
        _ = FoodRepository.log(food: food, grams: 40, servings: 1, unit: .servings, amount: 1, meal: .breakfast, context: a)
        _ = FoodRepository.quickAdd(Nutrition(kcal: 200, protein: 10, carbs: 20, fat: 5), meal: .snacks, context: a)
        a.insert(WeightEntry(date: .now, kg: 80.25))
        a.insert(DayStatus(day: Calendar.current.startOfDay(for: .now), isComplete: true))
        try a.save()

        let items = try NutritionSync(context: a, defaults: da).items()
        let (b, db) = try store()
        try NutritionSync(context: b, defaults: db).apply(upserts: items, deletes: [])
        let back = try NutritionSync(context: b, defaults: db).items()
        XCTAssertEqual(Set(items.keys), Set(back.keys))
        for (k, v) in items { XCTAssertEqual(back[k], v, k) }

        let logs = try b.fetch(FetchDescriptor<LogEntry>())
        XCTAssertEqual(logs.count, 2)
        XCTAssertEqual(logs.first { $0.food != nil }?.food?.name, "Oats")       // the log still points at its food
    }

    func test_foodEditKeepsLogLinkAndDeleteRemoves() throws {
        let (a, da) = try store()
        let food = FoodItem(name: "Rice", per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3))
        a.insert(food)
        let log = FoodRepository.log(food: food, grams: 150, meal: .lunch, context: a)
        try a.save()
        let (b, db) = try store()
        try NutritionSync(context: b, defaults: db).apply(upserts: try NutritionSync(context: a, defaults: da).items(), deletes: [])

        food.name = "Jasmine rice"
        try a.save()
        let edited = try NutritionSync(context: a, defaults: da).items()
        let foodKey = "food:\(food.id.uuidString)"
        try NutritionSync(context: b, defaults: db).apply(upserts: [foodKey: edited[foodKey]!], deletes: [])
        XCTAssertEqual(try b.fetch(FetchDescriptor<LogEntry>()).first?.food?.name, "Jasmine rice")

        try NutritionSync(context: b, defaults: db).apply(upserts: [:], deletes: ["log:\(log.id.uuidString)"])
        XCTAssertTrue(try b.fetch(FetchDescriptor<LogEntry>()).isEmpty)
        XCTAssertEqual(try b.fetch(FetchDescriptor<FoodItem>()).count, 1)
    }
}

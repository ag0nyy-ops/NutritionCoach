import XCTest
@testable import HealthSyncCore

final class DietaryWriteTests: XCTestCase {
    func test_logSavesOneTaggedFoodEntry() async throws {
        let (client, store) = makeClient(.liquid)
        let id = UUID()
        try await client.log(DietaryEntry(id: id, name: "Celsius", date: at(8), amounts: [.water: 355, .caffeine: 200, .dietaryEnergy: 10, .sugar: 0]))

        XCTAssertEqual(store.foodEntries.count, 1)
        let food = store.foodEntries[0]
        XCTAssertEqual(food.metadata[HealthSyncKey.foodName], "Celsius")
        XCTAssertEqual(food.metadata[HealthSyncKey.app], "liquid")
        XCTAssertEqual(food.metadata["LiquidEntryID"], id.uuidString)
        XCTAssertEqual(Set(food.members.map(\.quantity)), [.water, .caffeine, .dietaryEnergy], "zero amounts are not saved")
        XCTAssertTrue(food.members.allSatisfy { $0.metadata[HealthSyncKey.entryID] == id.uuidString })
        XCTAssertEqual(store.allQuantities.count, 3, "members show up in plain quantity reads too")
    }

    func test_reloggingReplacesTheOldCopy() async throws {
        let (client, store) = makeClient(.nutrition)
        var entry = DietaryEntry(name: "Mactein", date: at(12), amounts: [.dietaryEnergy: 640, .protein: 48, .carbohydrates: 70, .fat: 18])
        try await client.log(entry)
        entry.amounts[.protein] = 52
        try await client.log(entry)

        XCTAssertEqual(store.foodEntries.count, 1)
        let day = DayMath.day(containing: at(12), calendar: chicago)
        let macros = try await client.macros(in: day)
        XCTAssertEqual(macros.protein, 52)
        XCTAssertEqual(macros.kcal, 640)
    }

    func test_removeDeletesEntryAndMembers() async throws {
        let (client, store) = makeClient(.liquid)
        let entry = DietaryEntry(name: "Water", date: at(9), amounts: [.water: 500])
        try await client.log(entry)
        try await client.removeEntry(id: entry.id)
        XCTAssertTrue(store.foodEntries.isEmpty)
        XCTAssertTrue(store.allQuantities.isEmpty)
    }

    func test_removeAlsoFindsEntriesWrittenBeforeHealthSync() async throws {
        let (client, store) = makeClient(.nutrition)
        let id = UUID()
        // What NutritionCoach's HealthNutrition.write saves today: only its own key and the food name.
        let meta = ["NutritionCoachEntryID": id.uuidString, HealthSyncKey.foodName: "Eggs"]
        store.seed(food: FoodSample(start: at(7), metadata: meta, members: [QuantitySample(quantity: .protein, value: 12, start: at(7), metadata: meta)]),
                   source: nutritionSource)
        try await client.removeEntry(id: id)
        XCTAssertTrue(store.foodEntries.isEmpty)
        XCTAssertTrue(store.allQuantities.isEmpty)
    }

    func test_cantDeleteAnotherAppsEntry() async throws {
        let (nutrition, store) = makeClient(.nutrition)
        let id = UUID()
        store.seed(food: taggedFood(.liquid, name: "Shake", at: at(16), [.protein: 30], id: id), source: liquidSource)
        try await nutrition.removeEntry(id: id)
        XCTAssertEqual(store.foodEntries.count, 1, "HealthKit only lets an app delete its own samples")
    }

    func test_typesWithoutWriteAccessAreLeftOut() async throws {
        let (client, store) = makeClient(.liquid, denied: [.quantity(.caffeine)])
        try await client.log(DietaryEntry(name: "Coffee", date: at(8), amounts: [.water: 240, .caffeine: 95]))
        XCTAssertEqual(store.allQuantities.map(\.quantity), [.water])
    }

    func test_nothingToSaveSavesNothing() async throws {
        let (client, store) = makeClient(.liquid)
        try await client.log(DietaryEntry(name: "Air", date: at(8), amounts: [.water: 0, .caffeine: -5, .sugar: .nan]))
        XCTAssertTrue(store.foodEntries.isEmpty)
    }
}

final class DietaryReadTests: XCTestCase {
    func test_entriesFromEveryWriterGroupedOnce() async throws {
        let (nutrition, store) = makeClient(.nutrition)
        store.seed(food: taggedFood(.liquid, name: "Protein shake", at: at(16), [.dietaryEnergy: 160, .protein: 30, .water: 330]), source: liquidSource)
        // An untagged app that writes a food's samples with one timestamp.
        store.seed([QuantitySample(quantity: .dietaryEnergy, value: 300, start: at(13), metadata: [HealthSyncKey.foodName: "Burrito bowl"]),
                    QuantitySample(quantity: .protein, value: 25, start: at(13))], source: fitnessPal)
        try await nutrition.log(DietaryEntry(name: "Oats", date: at(7), amounts: [.dietaryEnergy: 380, .carbohydrates: 60]))

        let day = DayMath.day(containing: at(12), calendar: chicago)
        let all = try await nutrition.dietaryEntries(in: day)
        XCTAssertEqual(all.map(\.name), ["Oats", "Burrito bowl", "Protein shake"])

        let imports = try await nutrition.dietaryEntries(in: day, sources: .excludingOwn)
        XCTAssertEqual(imports.count, 2)
        let bowl = try XCTUnwrap(imports.first { $0.origin == .other(fitnessPal) })
        XCTAssertEqual(bowl.macros, Macros(kcal: 300, protein: 25))
        XCTAssertEqual(bowl.legacyImportKey, "com.myfitnesspal.mfp|\(Int(at(13).timeIntervalSince1970))",
                       "same key NutritionCoach already stores as LogEntry.healthKey")
        let shake = try XCTUnwrap(imports.first { $0.origin == .app(.liquid) })
        XCTAssertEqual(shake[.water], 330)
    }

    func test_twoCopiesOfOneEntryCountOnce() async throws {
        let (nutrition, store) = makeClient(.nutrition)
        let id = UUID()
        // A crash between "delete old copy" and "save new one" in another app left two copies.
        store.seed(food: taggedFood(.liquid, name: "Shake", at: at(16), [.protein: 30], id: id), source: liquidSource)
        store.seed(food: taggedFood(.liquid, name: "Shake", at: at(16), [.protein: 30], id: id), source: liquidSource)
        let day = DayMath.day(containing: at(16), calendar: chicago)
        let entries = try await nutrition.dietaryEntries(in: day)
        XCTAssertEqual(entries.count, 1)
        let protein = try await nutrition.total(.protein, in: day)
        XCTAssertEqual(protein, 30)
    }

    func test_waterTotalWithoutDoubleCounting() async throws {
        // Liquid logs every drink's water. NutritionCoach may log water from a food too. The liquid tracker's own number
        // should be Liquid's drinks plus water from other apps, and here a soup.
        let (liquid, store) = makeClient(.liquid)
        try await liquid.log(DietaryEntry(name: "Water", date: at(9), amounts: [.water: 500]))
        try await liquid.log(DietaryEntry(name: "Water", date: at(14), amounts: [.water: 750]))
        store.seed(food: taggedFood(.nutrition, name: "Soup", at: at(18), [.water: 250, .dietaryEnergy: 120]), source: nutritionSource)
        store.seed([QuantitySample(quantity: .water, value: 400, start: at(10, day: -1))], source: fitnessPal)   // yesterday

        let all = try await liquid.dietaryTotal(.water, on: at(12), calendar: chicago)
        XCTAssertEqual(all, 1500)
        let mine = try await liquid.dietaryTotal(.water, on: at(12), sources: .only([.liquid]), calendar: chicago)
        XCTAssertEqual(mine, 1250)
    }

    func test_caffeineFromOtherAppsOnly() async throws {
        let (liquid, store) = makeClient(.liquid)
        try await liquid.log(DietaryEntry(name: "Coffee", date: at(8), amounts: [.caffeine: 95]))
        store.seed([QuantitySample(quantity: .caffeine, value: 150, start: at(11))], source: fitnessPal)
        store.seed([QuantitySample(quantity: .caffeine, value: 80, start: at(20, day: -1))], source: fitnessPal)
        let doses = try await liquid.caffeineDoses(since: at(0))
        XCTAssertEqual(doses.map(\.value), [150])
    }

    func test_kcalEstimateFromMacros() {
        let r = Dedupe.dietaryEntries([
            QuantitySample(quantity: .protein, value: 10, start: at(8), source: fitnessPal),
            QuantitySample(quantity: .fat, value: 10, start: at(8), source: fitnessPal),
        ])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].kcalOrEstimate, 130)
    }
}

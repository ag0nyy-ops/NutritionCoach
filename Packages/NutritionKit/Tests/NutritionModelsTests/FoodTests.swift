import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
}

final class FoodAPITests: XCTestCase {
    func test_openFoodFactsSearchParsesRealResponse() throws {
        let foods = FoodAPI.parseOFFSearch(try fixture("off_search"))
        XCTAssertEqual(foods.count, 3)
        let shake = try XCTUnwrap(foods.first)
        XCTAssertEqual(shake.name, "Chocolate Protein Shake")
        XCTAssertEqual(shake.brand, "Premier Protein")
        XCTAssertEqual(shake.barcode, "0643843714477")
        XCTAssertEqual(shake.source, .off)
        XCTAssertEqual(shake.per100g.kcal, 49.2, accuracy: 0.1)
        XCTAssertEqual(shake.per100g.protein, 9.23, accuracy: 0.01)
        XCTAssertEqual(shake.servingGrams, 325)
        XCTAssertEqual(shake.perServing.kcal, 160, accuracy: 1)              // matches the "160 kcal" on the label
        XCTAssertEqual(shake.perServing.protein, 30, accuracy: 0.5)
        XCTAssertEqual(shake.per100g.sodiumMg, 70.8, accuracy: 0.1)           // OFF reports grams; we store mg
    }

    func test_openFoodFactsBarcodeProduct() throws {
        let f = try XCTUnwrap(FoodAPI.parseOFFProduct(try fixture("off_barcode")))
        XCTAssertEqual(f.per100g.kcal, 385)
        XCTAssertEqual(f.per100g.carbs, 71.15, accuracy: 0.01)
        XCTAssertEqual(f.servingGrams, 52)
        XCTAssertEqual(f.brand, "Simply Asia")
        XCTAssertNil(FoodAPI.parseOFFProduct(Data(#"{"status":0,"status_verbose":"product not found"}"#.utf8)))
    }

    func test_usdaSearchParsesFoundationFoodsViaAtwaterEnergy() throws {
        let foods = FoodAPI.parseUSDASearch(try fixture("usda_search"))
        XCTAssertFalse(foods.isEmpty)
        let chicken = try XCTUnwrap(foods.first)
        XCTAssertEqual(chicken.source, .usda)
        XCTAssertEqual(chicken.externalID, "2646170")
        XCTAssertTrue(chicken.name.lowercased().contains("chicken"))
        XCTAssertEqual(chicken.per100g.kcal, 106, "Foundation foods have no energy 1008: use Atwater 2047")
        XCTAssertEqual(chicken.per100g.protein, 22.5)
        XCTAssertEqual(chicken.per100g.carbs, 0)
        XCTAssertEqual(chicken.per100g.sodiumMg, 65.8)
        XCTAssertEqual(chicken.per100g.cholesterolMg, 72.7)
        // the full panel: only what USDA listed, converted to each nutrient's unit
        XCTAssertEqual(chicken.micros[Nutrient.sodium.rawValue], 65.8)                  // mg
        XCTAssertEqual(chicken.micros[Nutrient.saturatedFat.rawValue], 0.349)           // g
        XCTAssertEqual(chicken.micros[Nutrient.cholesterol.rawValue], 72.7)
        XCTAssertEqual(chicken.state, .raw)
        // a negative "carbohydrate by difference" is clamped
        XCTAssertTrue(foods.allSatisfy { $0.per100g.carbs >= 0 })
    }

    func test_usdaServingTextIsTidied() {
        let json = #"{"foods":[{"fdcId":1,"description":"GREEK YOGURT","dataType":"Branded","brandName":"CHOBANI","gtinUpc":"0818290010001","servingSize":150,"servingSizeUnit":"g","householdServingFullText":"5.3 ONZ","foodNutrients":[{"nutrientId":1008,"value":80},{"nutrientId":1003,"value":8.7}]}]}"#
        let f = FoodAPI.parseUSDASearch(Data(json.utf8)).first
        XCTAssertEqual(f?.name, "Greek Yogurt"); XCTAssertEqual(f?.servingLabel, "5.3 oz (150 g)"); XCTAssertEqual(f?.brand, "CHOBANI"); XCTAssertEqual(f?.servingGrams, 150)
    }

    /// A food with no barcode must not log as 100 g when the source says what a serving is.
    func test_usdaSurveyFoodsUseTheirPortionsAndUnknownOnesSayPer100g() throws {
        let foods = FoodAPI.parseUSDASearch(try fixture("usda_search_fndds"))        // real response: "egg whole raw", FNDDS then SR Legacy
        let egg = try XCTUnwrap(foods.first)
        XCTAssertEqual(egg.servingLabel, "1 egg (50 g)"); XCTAssertEqual(egg.servingGrams, 50)
        XCTAssertEqual(egg.defaultPortion, Portion(.servings, 1))
        XCTAssertEqual(egg.perServing.kcal, egg.per100g.kcal / 2, accuracy: 1e-9)                      // nutrition stays per gram
        XCTAssertEqual(egg.servings.map(\.label), ["1 serving (50 g)", "1 cup (245 g)"])
        // SR Legacy search results carry no portions: the fallback is explicit, not a silent "100 g" serving
        let sr = try XCTUnwrap(foods.last)
        XCTAssertEqual(sr.servingLabel, "per 100 g"); XCTAssertEqual(sr.defaultPortion, Portion(.grams, 100)); XCTAssertTrue(sr.serving.isPer100g)
    }

    func test_openFoodFactsServingLabelCarriesItsWeight() throws {
        let shake = try XCTUnwrap(FoodAPI.parseOFFSearch(try fixture("off_search")).first)
        XCTAssertEqual(shake.servingLabel, "1 serving (325 g)"); XCTAssertEqual(shake.defaultPortion, Portion(.servings, 1))
    }

    func test_parsersSurviveJunk() {
        XCTAssertTrue(FoodAPI.parseOFFSearch(Data("not json".utf8)).isEmpty)
        XCTAssertTrue(FoodAPI.parseUSDASearch(Data("{}".utf8)).isEmpty)
        // OFF product with a name but no nutrition at all is dropped
        XCTAssertTrue(FoodAPI.parseOFFSearch(Data(#"{"products":[{"code":"1","product_name":"Mystery","nutriments":{}}]}"#.utf8)).isEmpty)
        // OFF with only macros derives kcal
        let derived = FoodAPI.parseOFFSearch(Data(#"{"products":[{"code":"2","product_name":"X","nutriments":{"proteins_100g":10,"carbohydrates_100g":20,"fat_100g":5}}]}"#.utf8))
        XCTAssertEqual(derived.first?.per100g.kcal, 165)
    }

    func test_urlsAreWellFormed() {
        XCTAssertEqual(FoodSearchService.offSearchURL("greek yogurt")?.host, "world.openfoodfacts.org")
        XCTAssertTrue(FoodSearchService.offSearchURL("a b&c")!.absoluteString.contains("a%20b%26c"))
        XCTAssertNil(FoodSearchService.offProductURL("12ab"))
        XCTAssertEqual(FoodSearchService.usdaHeaders(""), ["X-Api-Key": "DEMO_KEY"])
        XCTAssertEqual(FoodSearchService.usdaHeaders("abc123"), ["X-Api-Key": "abc123"])
        XCTAssertFalse(FoodSearchService.usdaSearchURL("rice")!.absoluteString.contains("key"), "the key is never part of a URL")
    }
}

@MainActor final class FoodRepositoryTests: XCTestCase {
    private func container() throws -> ModelContainer { try SharedStore.makeContainer(inMemory: true) }

    func test_loggingUpdatesUsageAndUpsertDedupes() throws {
        let c = try container(), ctx = c.mainContext
        let cand = FoodCandidate(name: "Premier Protein Shake", brand: "Premier Protein", barcode: "0643843714477", externalID: "0643843714477", source: .off,
                                 per100g: Nutrition(kcal: 49.2, protein: 9.2, carbs: 1.2, fat: 0.9), servingGrams: 325, servingLabel: "1 shake")
        let a = FoodRepository.upsert(cand, context: ctx)
        let again = FoodCandidate(name: "premier protein shake", brand: "PREMIER PROTEIN", source: .off, per100g: cand.per100g)
        XCTAssertTrue(a === FoodRepository.upsert(again, context: ctx), "same name+brand must not create a second library entry")
        let e = FoodRepository.log(food: a, grams: 325, servings: 1, meal: .breakfast, context: ctx)
        XCTAssertEqual(a.useCount, 1); XCTAssertNotNil(a.lastUsed)
        XCTAssertEqual(e.nutrition.kcal, 160, accuracy: 1)
        XCTAssertEqual(FoodRepository.candidate(a).useCount, 1)
        withExtendedLifetime(c) {}
    }

    func test_twoDatabaseFoodsWithOneNameStayTwoLibraryFoods() throws {
        let c = try container(), ctx = c.mainContext
        // the Big Mac as USDA weighed it and as McDonald's publishes it (per item, no weight)
        let lab = FoodCandidate(name: "Big Mac", brand: "McDonald's", externalID: "170720", source: .usda, per100g: Nutrition(kcal: 257, protein: 11.8, carbs: 20.1, fat: 15), servingGrams: 219, servingLabel: "1 item (219 g)")
        let menu = FoodCandidate(name: "Big Mac", brand: "McDonald's", externalID: "ms180", source: .restaurant, per100g: Nutrition(kcal: 540, protein: 25, carbs: 46, fat: 28), servingGrams: 100, servingLabel: "1 burger")
        let a = FoodRepository.upsert(lab, context: ctx), b = FoodRepository.upsert(menu, context: ctx)
        XCTAssertFalse(a === b, "logging the menu item must not reuse the lab item's numbers")
        XCTAssertEqual(b.per100g.kcal, 540); XCTAssertEqual(a.per100g.kcal, 257)
        XCTAssertTrue(a === FoodRepository.upsert(lab, context: ctx)); XCTAssertTrue(b === FoodRepository.upsert(menu, context: ctx))
        // the same barcode is still the same product, whatever the source
        var off = FoodCandidate(name: "Glorp Bar", brand: "Glorp", barcode: "0012345678905", externalID: "0012345678905", source: .off, per100g: Nutrition(kcal: 400, protein: 30, carbs: 40, fat: 12))
        let x = FoodRepository.upsert(off, context: ctx)
        off.source = .usda; off.externalID = "999"; off.barcode = "12345678905"
        XCTAssertTrue(x === FoodRepository.upsert(off, context: ctx))
        withExtendedLifetime(c) {}
    }

    /// A food saved to the library keeps one serving; its other household servings come back from the bundled index.
    func test_savedFoodGetsItsAlternateServingsBackFromTheIndex() async throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = FileManager.default.temporaryDirectory.appending(path: "hub-\(UUID().uuidString)")
        let hub = FoodSearchHub(bundled: repo.appending(path: "App/Resources/foods.sqlite"), folder: folder)
        _ = await hub.engine
        let c = try container(), ctx = c.mainContext
        let saved = FoodItem(name: "Big Mac (McDonalds)", source: .usda, per100g: Nutrition(kcal: 257, protein: 11.8, carbs: 20.1, fat: 15), servingGrams: 205, servingLabel: "1 McDonald's Big Mac")
        saved.externalID = "2706916"
        ctx.insert(saved)
        let candidate = FoodRepository.candidate(saved)
        XCTAssertTrue(candidate.servings.isEmpty, "the library keeps one serving")
        let labels = hub.alternateServings(for: candidate).map(\.label)
        XCTAssertTrue(labels.contains { $0.localizedCaseInsensitiveContains("Grand Mac") } && labels.contains { $0.localizedCaseInsensitiveContains("Mac Jr") }, "\(labels)")
        XCTAssertTrue(labels.contains { $0.localizedCaseInsensitiveContains("mcdonald's") }, "the apostrophe-s is not cut: \(labels)")
        XCTAssertTrue(hub.alternateServings(for: FoodCandidate(name: "Mine", source: .custom, per100g: Nutrition())).isEmpty)
        try? FileManager.default.removeItem(at: folder)
        withExtendedLifetime(c) {}
    }

    func test_rawCookedLogEntryNutrition() throws {
        let c = try container(), ctx = c.mainContext
        let chicken = FoodItem(name: "Chicken Breast, raw", source: .usda, per100g: Nutrition(kcal: 120, protein: 22.5, carbs: 0, fat: 2.6), state: .raw)
        chicken.cookedYield = 0.75
        ctx.insert(chicken)
        XCTAssertTrue(chicken.canSwitchPrep)
        XCTAssertEqual(FoodRepository.defaultPrep(chicken), .raw)                       // meats default to raw
        let raw = FoodRepository.log(food: chicken, grams: 227, prep: .raw, meal: .lunch, context: ctx)
        let cooked = FoodRepository.log(food: chicken, grams: 227, prep: .cooked, meal: .lunch, context: ctx)
        XCTAssertEqual(raw.nutrition.kcal, 272.4, accuracy: 0.1)
        XCTAssertEqual(cooked.nutrition.kcal, 363.2, accuracy: 0.1)                     // 227 g cooked is more meat than 227 g raw
        let rice = FoodItem(name: "Jasmine Rice, cooked", source: .usda, per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3), state: .cooked)
        XCTAssertEqual(FoodRepository.defaultPrep(rice), .cooked)
        // a meat whose numbers and serving are for the cooked food is logged as cooked: one 8.1 g slice is 44 kcal, not 8.1 g of raw bacon (15 kcal)
        let bacon = FoodItem(name: "Pork, cured, bacon, cooked, baked", source: .usda, per100g: Nutrition(kcal: 548, protein: 36, carbs: 1.4, fat: 43), servingGrams: 8.1, servingLabel: "1 slice (8.1 g)", state: .cooked)
        bacon.cookedYield = 0.35
        ctx.insert(bacon)
        XCTAssertEqual(FoodRepository.defaultPrep(bacon), .cooked)
        XCTAssertEqual(FoodRepository.log(food: bacon, grams: 8.1, prep: FoodRepository.defaultPrep(bacon), meal: .breakfast, context: ctx).nutrition.kcal, 44.4, accuracy: 0.1)
        withExtendedLifetime(c) {}
    }

    func test_copyDayAndDayStatus() throws {
        let c = try container(), ctx = c.mainContext
        let f = FoodItem(name: "Rice", per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3))
        ctx.insert(f)
        let day1 = Date(timeIntervalSince1970: 1_800_000_000), day2 = day1.addingTimeInterval(86400)
        let e1 = FoodRepository.log(food: f, grams: 300, meal: .lunch, day: day1, context: ctx)
        let q = FoodRepository.quickAdd(Nutrition(kcal: 480, protein: 56, carbs: 29, fat: 21), meal: .snacks, day: day1, context: ctx)
        XCTAssertEqual(FoodRepository.copy([e1, q], to: day2, context: ctx), 2)
        let copied = try ctx.fetch(FetchDescriptor<LogEntry>()).filter { Calendar.current.isDate($0.day, inSameDayAs: day2) }
        XCTAssertEqual(copied.count, 2)
        XCTAssertEqual(copied.map(\.nutrition.kcal).sorted(), [390, 480])
        XCTAssertEqual(f.useCount, 1, "copying isn't a new use of the food")
        FoodRepository.setComplete(true, day: day2, context: ctx)
        FoodRepository.setComplete(false, day: day2, context: ctx)
        let status = try ctx.fetch(FetchDescriptor<DayStatus>())
        XCTAssertEqual(status.count, 1); XCTAssertFalse(status[0].isComplete)
        withExtendedLifetime(c) {}
    }

    func test_defaultMealByTimeOfDay() {
        func at(_ h: Int, _ m: Int = 0) -> Date { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: .now)! }
        XCTAssertEqual(FoodRepository.defaultMeal(at: at(7)), .breakfast)
        XCTAssertEqual(FoodRepository.defaultMeal(at: at(12)), .lunch)
        XCTAssertEqual(FoodRepository.defaultMeal(at: at(18)), .dinner)
        XCTAssertEqual(FoodRepository.defaultMeal(at: at(22)), .snacks)
    }

    func test_recipeBecomesALoggableFood() throws {
        let c = try container(), ctx = c.mainContext
        let r = Recipe(name: "Chicken + Rice Prep", ingredients: [
            RecipeIngredient(foodID: UUID(), name: "chicken", grams: 1360, total: Nutrition(kcal: 1632, protein: 306, carbs: 0, fat: 35.4)),
            RecipeIngredient(foodID: UUID(), name: "rice", grams: 400, total: Nutrition(kcal: 1440, protein: 28, carbs: 320, fat: 2.4)),
        ], cookedGrams: 2350, servings: 5)
        ctx.insert(r)
        let f = FoodRepository.saveRecipe(r, context: ctx)
        XCTAssertEqual(f.source, .recipe)
        XCTAssertEqual(f.servingGrams, 470)
        XCTAssertEqual(f.perServing.kcal, 3072.0 / 5, accuracy: 0.5)
        XCTAssertTrue(f === FoodRepository.saveRecipe(r, context: ctx), "saving again updates the same food")
        withExtendedLifetime(c) {}
    }
}

final class PanelParsingTests: XCTestCase {
    func test_usdaUnitsAreConvertedAndMissingNutrientsStayMissing() throws {
        let json = #"{"foods":[{"fdcId":9,"description":"Test","dataType":"Foundation","foodNutrients":[{"nutrientId":1008,"value":50,"unitName":"KCAL"},{"nutrientId":1162,"value":12,"unitName":"MG"},{"nutrientId":1185,"value":0.0003,"unitName":"G"},{"nutrientId":1106,"value":45,"unitName":"UG"},{"nutrientId":1079,"value":2000,"unitName":"MG"}]}]}"#
        let f = try XCTUnwrap(FoodAPI.parseUSDASearch(Data(json.utf8)).first)
        XCTAssertEqual(f.micros[Nutrient.vitaminC.rawValue], 12)                       // mg
        XCTAssertEqual(f.micros[Nutrient.vitaminK.rawValue] ?? 0, 300, accuracy: 1e-6)  // 0.0003 g -> 300 mcg
        XCTAssertEqual(f.micros[Nutrient.vitaminA.rawValue], 45)                       // mcg
        XCTAssertEqual(f.micros[Nutrient.fiber.rawValue] ?? 0, 2, accuracy: 1e-9)      // 2000 mg -> 2 g
        XCTAssertNil(f.micros[Nutrient.zinc.rawValue], "not reported by USDA: not listed, not 0")
    }

    func test_openFoodFactsGramsBecomeMgAndMcg() throws {
        let json = #"{"products":[{"code":"1","product_name":"X","nutriments":{"energy-kcal_100g":100,"vitamin-c_100g":0.012,"vitamin-d_100g":0.000005,"calcium_100g":0.12,"iron_100g":0}}]}"#
        let f = try XCTUnwrap(FoodAPI.parseOFFSearch(Data(json.utf8)).first)
        XCTAssertEqual(f.micros[Nutrient.vitaminC.rawValue] ?? 0, 12, accuracy: 1e-6)
        XCTAssertEqual(f.micros[Nutrient.vitaminD.rawValue] ?? 0, 5, accuracy: 1e-6)
        XCTAssertEqual(f.micros[Nutrient.calcium.rawValue] ?? 0, 120, accuracy: 1e-6)
        XCTAssertEqual(f.micros[Nutrient.iron.rawValue], 0, "a listed 0 is a real 0")
        XCTAssertNil(f.micros[Nutrient.potassium.rawValue])
    }
}

@MainActor final class EntryPanelTests: XCTestCase {
    func test_entryPanelScalesWithGramsAndPrep() throws {
        let c = try SharedStore.makeContainer(inMemory: true), ctx = c.mainContext
        let f = FoodItem(name: "Chicken, raw", source: .usda, per100g: Nutrition(kcal: 120, protein: 22.5, carbs: 0, fat: 2.6), state: .raw)
        f.cookedYield = 0.75; f.micros = [Nutrient.sodium.rawValue: 60, Nutrient.zinc.rawValue: 1]
        ctx.insert(f)
        let e = FoodRepository.log(food: f, grams: 200, prep: .raw, meal: .lunch, context: ctx)
        XCTAssertEqual(e.panel[Nutrient.sodium.rawValue], 120)
        XCTAssertNil(e.panel[Nutrient.vitaminC.rawValue])
        let cooked = FoodRepository.log(food: f, grams: 150, prep: .cooked, meal: .lunch, context: ctx)   // 150 g cooked = 200 g raw
        XCTAssertEqual(cooked.panel[Nutrient.sodium.rawValue] ?? 0, 120, accuracy: 1e-9)
        let imported = LogEntry(food: nil, grams: 0, meal: .snacks)
        imported.extras = [Nutrient.caffeine.rawValue: 95]
        XCTAssertEqual(imported.panel[Nutrient.caffeine.rawValue], 95)
        withExtendedLifetime(c) {}
    }
}

final class HealthMappingTests: XCTestCase {
    func test_everyHealthKitIdentifierInTheCatalogIsReal() {
        for n in Nutrient.allCases where n.healthKitName != nil {
            XCTAssertNotNil(HealthNutrition.type(for: n), "\(n) -> HKQuantityTypeIdentifier\(n.healthKitName!) doesn't exist")
        }
        XCTAssertEqual(Nutrient.allCases.filter { $0.healthKitName == nil }.map(\.rawValue).sorted(), ["addedSugar", "transFat"])   // Health has no such types
        XCTAssertTrue(HealthNutrition.allTypes.count > 25)
    }

    func test_groupsSamplesByAppAndMomentAndBuildsOneEntry() throws {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func s(_ id: String, _ v: Double, app: String = "com.macro", at: Date? = nil, food: String? = nil) -> HealthNutrition.RawSample {
            .init(start: at ?? t, bundle: app, source: "MacroFactor", typeID: id, value: v, foodType: food)
        }
        let raw = [s("HKQuantityTypeIdentifierDietaryEnergyConsumed", 480, food: "Chicken bowl"), s("HKQuantityTypeIdentifierDietaryProtein", 56),
                   s("HKQuantityTypeIdentifierDietaryCarbohydrates", 29), s("HKQuantityTypeIdentifierDietaryFatTotal", 21),
                   s("HKQuantityTypeIdentifierDietarySodium", 700), s("HKQuantityTypeIdentifierDietaryVitaminC", 12),
                   s("HKQuantityTypeIdentifierDietaryEnergyConsumed", 150, app: "com.other"),                       // another app, same moment
                   s("HKQuantityTypeIdentifierDietaryEnergyConsumed", 90, at: t.addingTimeInterval(3600))]          // same app, later
        let groups = HealthNutrition.group(raw)
        XCTAssertEqual(groups.count, 3)
        let e = try XCTUnwrap(HealthNutrition.entry(from: groups["com.macro|\(Int(t.timeIntervalSince1970))"]!))
        XCTAssertEqual(e.nutrition.kcal, 480); XCTAssertEqual(e.nutrition.protein, 56)
        XCTAssertEqual(e.title, "Chicken bowl"); XCTAssertEqual(e.source, "MacroFactor")
        XCTAssertEqual(e.panel[Nutrient.sodium.rawValue], 700); XCTAssertEqual(e.panel[Nutrient.vitaminC.rawValue], 12)
        XCTAssertNil(e.panel[Nutrient.zinc.rawValue])
        XCTAssertEqual(e.key, "com.macro|\(Int(t.timeIntervalSince1970))")
    }

    func test_entriesWithoutCaloriesOrMacrosAreSkippedAndEnergyIsDerivedWhenMissing() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let onlyCaffeine = [HealthNutrition.RawSample(start: t, bundle: "a", source: "A", typeID: "HKQuantityTypeIdentifierDietaryCaffeine", value: 95, foodType: nil)]
        XCTAssertNil(HealthNutrition.entry(from: onlyCaffeine))
        let macrosOnly = [HealthNutrition.RawSample(start: t, bundle: "a", source: "A", typeID: "HKQuantityTypeIdentifierDietaryProtein", value: 10, foodType: nil),
                          HealthNutrition.RawSample(start: t, bundle: "a", source: "A", typeID: "HKQuantityTypeIdentifierDietaryFatTotal", value: 5, foodType: nil)]
        XCTAssertEqual(HealthNutrition.entry(from: macrosOnly)?.nutrition.kcal, 85)
    }

    func test_writtenSamplesCarryTheEntryIDAndOnlyListedNutrients() {
        let id = UUID()
        let e = HealthFoodEntry(id: id, name: "Rice", date: .now, nutrition: Nutrition(kcal: 390, protein: 8, carbs: 84, fat: 1),
                                panel: [Nutrient.sodium.rawValue: 5, Nutrient.zinc.rawValue: 0, Nutrient.transFat.rawValue: 0.1])
        let samples = HealthNutrition.samples(for: e)
        XCTAssertTrue(samples.allSatisfy { ($0.metadata?[HealthNutrition.entryKey] as? String) == id.uuidString })
        let ids = Set(samples.map(\.quantityType.identifier))
        XCTAssertTrue(ids.contains("HKQuantityTypeIdentifierDietaryEnergyConsumed")); XCTAssertTrue(ids.contains("HKQuantityTypeIdentifierDietarySodium"))
        XCTAssertFalse(ids.contains("HKQuantityTypeIdentifierDietaryZinc"), "a 0 isn't written")
        XCTAssertEqual(samples.count, 5)    // energy, protein, carbs, fat, sodium (trans fat has no Health type)
        XCTAssertTrue(samples.allSatisfy { ($0.metadata?[HealthNutrition.syncAppKey] as? String) == "nutrition" })
        XCTAssertTrue(samples.allSatisfy { ($0.metadata?[HealthNutrition.syncEntryKey] as? String) == id.uuidString })
    }

    func test_addedSugarAndNutritionTotalsReachHealth() {
        func grams(_ e: HealthFoodEntry, _ id: String) -> Double? {
            HealthNutrition.samples(for: e).first { $0.quantityType.identifier == "HKQuantityTypeIdentifier" + id }?
                .quantity.doubleValue(for: .gram())
        }
        // A label that lists only added sugars still writes sugar (Health has no added-sugar type).
        let soda = HealthFoodEntry(id: UUID(), name: "Soda", date: .now, nutrition: Nutrition(kcal: 150, protein: 0, carbs: 39, fat: 0),
                                   panel: [Nutrient.addedSugar.rawValue: 39])
        XCTAssertEqual(grams(soda, "DietarySugar") ?? 0, 39, accuracy: 0.001)
        // Total sugars win over added sugars when both are listed.
        let yogurt = HealthFoodEntry(id: UUID(), name: "Yogurt", date: .now, nutrition: Nutrition(kcal: 150, protein: 6, carbs: 20, fat: 4),
                                     panel: [Nutrient.sugar.rawValue: 18, Nutrient.addedSugar.rawValue: 10])
        XCTAssertEqual(grams(yogurt, "DietarySugar") ?? 0, 18, accuracy: 0.001)
        // Totals kept only on the nutrition (older custom foods, Quick Add) are written too.
        var n = Nutrition(kcal: 200, protein: 3, carbs: 30, fat: 8); n.sugar = 22; n.fiber = 2; n.sodiumMg = 140
        let bar = HealthFoodEntry(id: UUID(), name: "Bar", date: .now, nutrition: n, panel: [:])
        XCTAssertEqual(grams(bar, "DietarySugar") ?? 0, 22, accuracy: 0.001)
        XCTAssertEqual(grams(bar, "DietaryFiber") ?? 0, 2, accuracy: 0.001)
        XCTAssertEqual(grams(bar, "DietarySodium") ?? 0, 0.14, accuracy: 0.0001)
    }

    func test_foodWaterIsWrittenInMillilitres() {
        let n = Nutrition(kcal: 95, protein: 0.5, carbs: 25, fat: 0.3)
        let water = HealthNutrition.estimatedWaterML(grams: 182, nutrition: n)      // one apple: about 156 g of water measured
        XCTAssertEqual(water, 182 * 0.985 - 25.8, accuracy: 0.001)
        XCTAssertEqual(HealthNutrition.estimatedWaterML(grams: 0, nutrition: n), 0)
        XCTAssertEqual(HealthNutrition.estimatedWaterML(grams: 30, nutrition: Nutrition(kcal: 160, protein: 2, carbs: 15, fat: 10)), 2.55, accuracy: 0.001)
        let e = HealthFoodEntry(id: UUID(), name: "Apple", date: .now, nutrition: n, panel: [:], waterML: water)
        let w = HealthNutrition.samples(for: e).first { $0.quantityType.identifier == "HKQuantityTypeIdentifierDietaryWater" }
        XCTAssertEqual(w?.quantity.doubleValue(for: .literUnit(with: .milli)) ?? 0, water, accuracy: 0.001)
    }

    func test_linkedAppDrinksGroupByIdAndCountWithoutCalories() throws {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        func s(_ id: String, _ v: Double, entry: String, food: String? = "Diet cola") -> HealthNutrition.RawSample {
            .init(start: t, bundle: "com.jay.Liquid", source: "Liquid", typeID: id, value: v, foodType: food, entryID: entry)
        }
        let raw = [s("HKQuantityTypeIdentifierDietaryCaffeine", 46, entry: "A"), s("HKQuantityTypeIdentifierDietarySodium", 40, entry: "A"),
                   s("HKQuantityTypeIdentifierDietaryWater", 352, entry: "A"),
                   s("HKQuantityTypeIdentifierDietaryWater", 500, entry: "B", food: "Water")]                // same moment, another pour
        let groups = HealthNutrition.group(raw)
        XCTAssertEqual(groups.count, 2)
        let cola = try XCTUnwrap(HealthNutrition.entry(from: groups["com.jay.Liquid|id:A"]!))
        XCTAssertEqual(cola.nutrition.kcal, 0)
        XCTAssertEqual(cola.panel[Nutrient.caffeine.rawValue], 46)
        XCTAssertEqual(cola.key, "com.jay.Liquid|id:A")
        XCTAssertEqual(cola.legacyKey, "com.jay.Liquid|\(Int(t.timeIntervalSince1970))")
        XCTAssertNil(HealthNutrition.entry(from: groups["com.jay.Liquid|id:B"]!), "plain water isn't food")
    }
}

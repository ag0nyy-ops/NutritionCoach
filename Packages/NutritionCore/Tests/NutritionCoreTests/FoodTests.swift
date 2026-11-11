import XCTest
@testable import NutritionCore

final class FoodTests: XCTestCase {
    // MARK: portions
    func test_portionConversions() {
        XCTAssertEqual(Portion(.grams, 300).grams(servingGrams: 100), 300)
        XCTAssertEqual(Portion(.ounces, 8).grams(servingGrams: 100), 226.796185, accuracy: 1e-5)
        XCTAssertEqual(Portion(.servings, 2.5).grams(servingGrams: 40), 100)
        XCTAssertEqual(Portion.convert(grams: 226.796185, to: .ounces, servingGrams: 1), 8, accuracy: 1e-5)
        XCTAssertEqual(Portion.convert(grams: 80, to: .servings, servingGrams: 40), 2)
        XCTAssertEqual(Portion.convert(grams: 80, to: .servings, servingGrams: 0), 0)
    }

    func test_nutritionForGrams() {
        let chicken = Nutrition(kcal: 120, protein: 22.5, carbs: 0, fat: 2.6)          // per 100 g raw
        let eightOz = chicken.forGrams(Portion(.ounces, 8).grams(servingGrams: 100))
        XCTAssertEqual(eightOz.kcal, 272.2, accuracy: 0.1)
        XCTAssertEqual(eightOz.protein, 51.0, accuracy: 0.1)
    }

    // MARK: search / dedupe / rank
    private func food(_ name: String, brand: String = "", barcode: String? = nil, source: FoodSource = .off,
                      fav: Bool = false, uses: Int = 0, last: Date? = nil) -> FoodCandidate {
        FoodCandidate(name: name, brand: brand, barcode: barcode, source: source, per100g: Nutrition(kcal: 100, protein: 10, carbs: 10, fat: 1),
                      isFavorite: fav, useCount: uses, lastUsed: last)
    }

    func test_stemmingMatchesPlurals() {
        XCTAssertEqual(FoodText.words("Chicken Breasts"), ["chicken", "breast"])
        XCTAssertEqual(FoodText.words("Berries"), ["berry"])
        XCTAssertGreaterThan(FoodSearch.textScore(food("Chicken breast, raw"), query: "chicken breasts"), 0)
        XCTAssertEqual(FoodSearch.textScore(food("Jasmine rice"), query: "chicken"), 0)
    }

    func test_dedupeByBarcodeAndNameBrand() {
        let local = food("Premier Protein Shake", brand: "Premier Protein", barcode: "0643843714477", source: .custom, uses: 3)
        let remote = [food("Chocolate Protein Shake", barcode: "643843714477"),                 // same barcode, leading zero differs
                      food("premier protein shake", brand: "PREMIER PROTEIN"),                  // same name+brand
                      food("Premier Protein Vanilla Shake", barcode: "0643843714507")]
        let out = FoodSearch.merge(local: [local], remote: remote, query: "premier protein")
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].source, .custom)                                                   // library entry wins
        XCTAssertEqual(out[1].barcode, "0643843714507")
    }

    func test_recentAndFrequentFoodsRankFirst() {
        let now = Date()
        let usda = food("Chicken breast, raw", source: .usda)
        let off = food("Chicken breast strips", brand: "Tyson")
        let often = food("Chicken Breast (my usual)", source: .custom, uses: 12, last: now.addingTimeInterval(-86400))
        let stale = food("Chicken breast roasted", source: .custom, uses: 1, last: now.addingTimeInterval(-60 * 86400))
        let fav = food("Chicken breast cutlet", fav: true)
        let out = FoodSearch.merge(local: [stale, often, fav], remote: [usda, off], query: "chicken breast", now: now).map(\.name)
        XCTAssertEqual(out.first, "Chicken Breast (my usual)")
        XCTAssertLessThan(out.firstIndex(of: "Chicken breast cutlet")!, out.firstIndex(of: "Chicken breast, raw")!)
        XCTAssertLessThan(out.firstIndex(of: "Chicken breast roasted")!, out.firstIndex(of: "Chicken breast strips")!)   // used beats never used
        XCTAssertEqual(Set(out).count, 5)
    }

    func test_emptyQueryShowsRecentsOnly() {
        let r = FoodSearch.recents([food("A", uses: 0), food("B", uses: 5, last: .now), food("C", fav: true)])
        XCTAssertEqual(r.map(\.name), ["C", "B"])      // favorite outranks frequency
    }

    func test_nonMatchingLocalFoodsAreFilteredOut() {
        XCTAssertTrue(FoodSearch.merge(local: [food("Rice", uses: 9)], remote: [], query: "chicken").isEmpty)
    }

    // MARK: describe parser
    func test_describeSpecExample() {
        let p = DescribeParser.parse("2 chicken breasts and a cup of jasmine rice")
        XCTAssertEqual(p, [ParsedFoodItem(query: "chicken breasts", quantity: 2, unit: nil),
                           ParsedFoodItem(query: "jasmine rice", quantity: 1, unit: .cup)])
    }

    func test_describeVariants() {
        XCTAssertEqual(DescribeParser.parse("8oz raw chicken, 300 g rice & 1 protein shake"),
                       [ParsedFoodItem(query: "raw chicken", quantity: 8, unit: .ounce),
                        ParsedFoodItem(query: "rice", quantity: 300, unit: .gram),
                        ParsedFoodItem(query: "protein shake", quantity: 1, unit: nil)])
        XCTAssertEqual(DescribeParser.parse("half an avocado").first, ParsedFoodItem(query: "avocado", quantity: 0.5))
        XCTAssertEqual(DescribeParser.parse("1 1/2 cups oatmeal").first, ParsedFoodItem(query: "oatmeal", quantity: 1.5, unit: .cup))
        XCTAssertEqual(DescribeParser.parse("a couple of eggs").first, ParsedFoodItem(query: "eggs", quantity: 2))
        XCTAssertEqual(DescribeParser.parse("I had three slices of bacon").first, ParsedFoodItem(query: "bacon", quantity: 3, unit: .slice))
        XCTAssertEqual(DescribeParser.parse("2 tbsp peanut butter").first, ParsedFoodItem(query: "peanut butter", quantity: 2, unit: .tablespoon))
        XCTAssertEqual(DescribeParser.parse("1/2 cup greek yogurt").first, ParsedFoodItem(query: "greek yogurt", quantity: 0.5, unit: .cup))
    }

    func test_describeKeepsCompoundDishNamesWhole() {
        XCTAssertEqual(DescribeParser.parse("a bowl of mac and cheese and 2 eggs").map(\.query), ["bowl of mac and cheese", "eggs"])
        XCTAssertEqual(DescribeParser.parse("fish and chips").map(\.query), ["fish and chips"])
    }

    func test_describeEmptyAndGarbage() {
        XCTAssertTrue(DescribeParser.parse("").isEmpty)
        XCTAssertTrue(DescribeParser.parse("  , and ,").isEmpty)
        XCTAssertEqual(DescribeParser.parse("banana").first, ParsedFoodItem(query: "banana", quantity: 1))
        XCTAssertEqual(DescribedUnit.ounce.gramsPerUnit!, Mass.gramsPerOunce)
        XCTAssertNil(DescribedUnit.cup.gramsPerUnit)
        XCTAssertEqual(DescribedUnit.cup.millilitersPerUnit, 240)
    }

    // MARK: label parser
    func test_labelParserTypicalPanel() {
        let ocr = ["Nutrition Facts", "8 servings per container", "Serving size 2/3 cup (55g)", "Amount per serving", "Calories 230",
                   "% Daily Value*", "Total Fat 8g 10%", "Saturated Fat 1g 5%", "Cholesterol 0mg 0%", "Sodium 160mg 7%",
                   "Total Carbohydrate 37g 13%", "Dietary Fiber 4g 14%", "Total Sugars 12g", "Includes 10g Added Sugars 20%", "Protein 3g"]
        let l = LabelParser.parse(lines: ocr)
        XCTAssertEqual(l.kcal, 230); XCTAssertEqual(l.fat, 8); XCTAssertEqual(l.carbs, 37); XCTAssertEqual(l.fiber, 4)
        XCTAssertEqual(l.sugar, 12); XCTAssertEqual(l.protein, 3); XCTAssertEqual(l.sodiumMg, 160)
        XCTAssertEqual(l.servingGrams, 55); XCTAssertEqual(l.servingsPerContainer, 8); XCTAssertTrue(l.isUsable)
        XCTAssertEqual(l.servingText, "2/3 cup (55g)")
    }

    func test_labelParserValueOnNextLineAndCaloriesFromFat() {
        let l = LabelParser.parse(lines: ["Serving Size 1 bar (40g)", "Calories", "190", "Calories from Fat 70", "Total Fat", "8g", "Total Carbohydrate 21g", "Protein", "20g"])
        XCTAssertEqual(l.kcal, 190); XCTAssertEqual(l.fat, 8); XCTAssertEqual(l.protein, 20); XCTAssertEqual(l.carbs, 21)
        XCTAssertEqual(l.servingGrams, 40)
    }

    func test_labelParserRejectsJunk() {
        XCTAssertFalse(LabelParser.parse(lines: ["hello world", "blurry text 12"]).isUsable)
        XCTAssertNil(LabelParser.parse(lines: ["Serving size 1 cup"]).servingGrams)       // volume only: caller must ask for grams
    }
}

final class LabelPlacementTests: XCTestCase {
    private let plot = CGRect(x: 0, y: 0, width: 300, height: 200)
    private let size = CGSize(width: 36, height: 16)

    func test_trailingAboveWhenNothingIsInTheWay() {
        let r = LabelPlacement.place(size: size, lineY: 100, plot: plot, obstacles: [], preferAbove: true)!
        XCTAssertEqual(r.maxX, plot.maxX - 4)
        XCTAssertLessThan(r.maxY, 100)
    }

    func test_flipsToOtherSideWhenTheTrendDotIsThere() {
        // trend end dot sits just above the goal line at the trailing edge
        let dot = CGRect(x: 280, y: 78, width: 14, height: 14)
        let r = LabelPlacement.place(size: size, lineY: 100, plot: plot, obstacles: [dot], preferAbove: true)!
        XCTAssertFalse(r.intersects(dot.insetBy(dx: -3, dy: -3)))
        XCTAssertGreaterThan(r.minY, 100)                 // went below the line, still at the trailing end
        XCTAssertGreaterThan(r.minX, 240)
    }

    func test_slidesLeftWhenBothSidesAtTheEndAreBlocked() {
        // a tall band + dot wrapping the goal line at the right edge
        let band = CGRect(x: 250, y: 60, width: 50, height: 80)
        let r = LabelPlacement.place(size: size, lineY: 100, plot: plot, obstacles: [band], preferAbove: true)!
        XCTAssertFalse(r.intersects(band.insetBy(dx: -3, dy: -3)))
        XCTAssertLessThan(r.maxX, 250)
        XCTAssertTrue(plot.contains(r))
    }

    func test_neverOverlapsAnythingAndGivesUpRatherThanCover() {
        let wall = CGRect(x: 0, y: 0, width: 300, height: 200)        // everything is data
        XCTAssertNil(LabelPlacement.place(size: size, lineY: 100, plot: plot, obstacles: [wall], preferAbove: false))
        // random scatter: whatever it returns must be clear of every obstacle and inside the plot
        var rng = SeededRNG(s: 5)
        for _ in 0..<200 {
            let obs = (0..<12).map { _ in CGRect(x: Double.random(in: 0..<290, using: &rng), y: Double.random(in: 0..<190, using: &rng), width: 10, height: 10) }
            if let r = LabelPlacement.place(size: size, lineY: CGFloat.random(in: 20..<180, using: &rng), plot: plot, obstacles: obs, preferAbove: Bool.random(using: &rng)) {
                XCTAssertTrue(plot.contains(r))
                XCTAssertFalse(obs.contains { $0.intersects(r) })
            }
        }
    }
}

final class CookingTests: XCTestCase {
    func test_rawToCookedUsesYield() {
        let raw = Nutrition(kcal: 120, protein: 22.5, carbs: 0, fat: 2.6)            // chicken breast per 100 g raw
        let cooked = Cooking.per100g(raw, from: .raw, to: .cooked, yield: 0.75)
        XCTAssertEqual(cooked.kcal, 160, accuracy: 1e-9)                              // design shows 165 for cooked
        XCTAssertEqual(cooked.protein, 30, accuracy: 1e-9)
        // and back
        XCTAssertEqual(Cooking.per100g(cooked, from: .cooked, to: .raw, yield: 0.75).kcal, 120, accuracy: 1e-9)
        // same total nutrition either way: 100 g raw -> 75 g cooked
        XCTAssertEqual(cooked.forGrams(75).kcal, raw.forGrams(100).kcal, accuracy: 1e-9)
    }

    func test_noConversionWhenUnknown() {
        let n = Nutrition(kcal: 100, protein: 10, carbs: 10, fat: 1)
        XCTAssertEqual(Cooking.per100g(n, from: .raw, to: .cooked, yield: 0), n)
        XCTAssertEqual(Cooking.per100g(n, from: .none, to: .cooked, yield: 0.75), n)
        XCTAssertEqual(Cooking.per100g(n, from: .raw, to: .raw, yield: 0.75), n)
    }

    func test_riceGainsWeight() {
        let dry = Nutrition(kcal: 360, protein: 7, carbs: 80, fat: 0.6)
        XCTAssertEqual(Cooking.per100g(dry, from: .raw, to: .cooked, yield: 2.8).kcal, 128.6, accuracy: 0.1)   // ~cooked jasmine rice
    }

    func test_stateAndYieldGuesses() {
        XCTAssertEqual(Cooking.guessState(from: "Chicken, breast, boneless, skinless, raw"), .raw)
        XCTAssertEqual(Cooking.guessState(from: "Jasmine Rice, cooked"), .cooked)
        XCTAssertEqual(Cooking.guessState(from: "Slim Jim Giant"), FoodState.none)
        XCTAssertEqual(Cooking.defaultYield(for: "Chicken Breast"), 0.75)
        XCTAssertEqual(Cooking.defaultYield(for: "Jasmine rice"), 2.8)
        XCTAssertNil(Cooking.defaultYield(for: "Greek yogurt"))
        XCTAssertTrue(Cooking.defaultsToRaw("93/7 Ground Beef"))
        XCTAssertFalse(Cooking.defaultsToRaw("Jasmine rice"))          // rice isn't a meat: no raw default
    }

    func test_recipeMatchesTheDesignExample() {
        // Design: 1,360 g raw chicken + 400 g dry rice + 15 g oil + 30 g soy sauce + 10 g seasoning, 2,350 g cooked, 5 servings.
        let chicken = Nutrition(kcal: 120, protein: 22.5, carbs: 0, fat: 2.6)
        let rice = Nutrition(kcal: 360, protein: 7, carbs: 80, fat: 0.6)
        let oil = Nutrition(kcal: 884, protein: 0, carbs: 0, fat: 100)
        let soy = Nutrition(kcal: 53, protein: 8, carbs: 5, fat: 0)
        let seasoning = Nutrition(kcal: 300, protein: 10, carbs: 60, fat: 2)
        let total = RecipeMath.total([(chicken, 1360), (rice, 400), (oil, 15), (soy, 30), (seasoning, 10)])
        XCTAssertEqual(total.kcal, 1632 + 1440 + 132.6 + 15.9 + 30, accuracy: 0.01)
        let per100 = RecipeMath.per100g(total: total, cookedGrams: 2350)
        XCTAssertEqual(per100.kcal, 138, accuracy: 0.6)                                  // "138 kcal / 100 g"
        XCTAssertEqual(RecipeMath.servingGrams(cookedGrams: 2350, servings: 5), 470)     // "PER SERVING · 470 G"
        XCTAssertEqual(per100.forGrams(470).kcal, 650, accuracy: 3)                      // "650 kcal"
        XCTAssertEqual(per100.forGrams(470).protein, 67, accuracy: 2)
        XCTAssertEqual(RecipeMath.per100g(total: total, cookedGrams: 0), Nutrition())
    }
}

final class DescribeResolverTests: XCTestCase {
    private func food(_ name: String, serving: Double = 100) -> FoodCandidate {
        FoodCandidate(name: name, source: .usda, per100g: Nutrition(kcal: 100, protein: 10, carbs: 10, fat: 1), servingGrams: serving)
    }

    func test_designExamples() {
        let items = DescribeParser.parse("2 chicken breasts, a cup of jasmine rice and a premier shake")
        XCTAssertEqual(items.count, 3)
        let chicken = DescribeResolver.grams(for: items[0], matched: food("Chicken Breast, raw"))
        XCTAssertEqual(chicken.grams, 340, accuracy: 0.1); XCTAssertFalse(chicken.estimated)          // "2 breasts · 340 g"
        let rice = DescribeResolver.grams(for: items[1], matched: food("Jasmine Rice, cooked"))
        XCTAssertEqual(rice.grams, 158, accuracy: 0.1)                                                  // "1 cup · 158 g"
        let shake = DescribeResolver.grams(for: items[2], matched: food("Premier Protein Shake", serving: 325))
        XCTAssertEqual(shake.grams, 325)                                                                // "1 bottle · 325 ml"
    }

    func test_massUnitsAreExactAndVolumeFallsBackToEstimate() {
        XCTAssertEqual(DescribeResolver.grams(for: ParsedFoodItem(query: "chicken", quantity: 8, unit: .ounce), matched: food("Chicken")).grams, 226.796185, accuracy: 1e-5)
        XCTAssertEqual(DescribeResolver.grams(for: ParsedFoodItem(query: "rice", quantity: 300, unit: .gram), matched: food("Rice")).grams, 300)
        let unknown = DescribeResolver.grams(for: ParsedFoodItem(query: "mystery sauce", quantity: 1, unit: .cup), matched: food("Mystery sauce"))
        XCTAssertEqual(unknown.grams, 240); XCTAssertTrue(unknown.estimated)
        XCTAssertEqual(DescribeResolver.grams(for: ParsedFoodItem(query: "peanut butter", quantity: 2, unit: .tablespoon), matched: food("Peanut butter")).grams, 258 / 8, accuracy: 0.01)
        let plain = DescribeResolver.grams(for: ParsedFoodItem(query: "thing", quantity: 3), matched: food("Thing"))
        XCTAssertEqual(plain.grams, 300); XCTAssertTrue(plain.estimated)
        XCTAssertEqual(DescribeResolver.grams(for: ParsedFoodItem(query: "bacon", quantity: 3, unit: .slice), matched: food("Bacon")).grams, 24)
    }
}

final class SearchQueryTests: XCTestCase {
    private let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 12))!

    func test_datesInQueries() {
        func d(_ q: String) -> DateComponents? { SearchQuery.date(in: q, now: now, calendar: cal).map { cal.dateComponents([.year, .month, .day], from: $0) } }
        XCTAssertEqual(d("nov 5"), DateComponents(year: 2026, month: 11, day: 5))
        XCTAssertEqual(d("November 5, 2025"), DateComponents(year: 2025, month: 11, day: 5))
        XCTAssertEqual(d("11/5"), DateComponents(year: 2026, month: 11, day: 5))
        XCTAssertEqual(d("dec 20"), DateComponents(year: 2025, month: 12, day: 20), "a future year-less date means last year's")
        // NSDataDetector resolves relative words against the real clock, not `now`, so compare against the real yesterday
        let realYesterday = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: -1, to: .now)!)
        XCTAssertEqual(SearchQuery.date(in: "yesterday", calendar: cal).map { cal.dateComponents([.year, .month, .day], from: $0) }, realYesterday)
        XCTAssertNil(d("chicken"))
        XCTAssertNil(d("chicken breast nov 5 and rice"))        // only a whole-query date counts
        XCTAssertNil(d("ab"))
    }

    func test_prefixWordMatching() {
        XCTAssertTrue(SearchQuery.matches("goa wei", in: "Goal weight"))
        XCTAssertTrue(SearchQuery.matches("usda", in: "USDA FoodData Central key"))
        XCTAssertFalse(SearchQuery.matches("goal rate", in: "Goal weight"))
        XCTAssertFalse(SearchQuery.matches("", in: "Goal weight"))
    }
}

final class NutrientTests: XCTestCase {
    func test_unitConversion() {
        XCTAssertEqual(NutrientUnit.mg.convert(1, from: .g), 1000, accuracy: 1e-9)
        XCTAssertEqual(NutrientUnit.mcg.convert(2, from: .mg), 2000, accuracy: 1e-9)
        XCTAssertEqual(NutrientUnit.g.convert(500, from: .mg), 0.5, accuracy: 1e-12)
    }

    func test_catalogIsConsistent() {
        XCTAssertEqual(Set(Nutrient.allCases.map(\.rawValue)).count, Nutrient.allCases.count)
        XCTAssertEqual(Nutrient.byUSDAID[1162], .vitaminC)
        XCTAssertEqual(Nutrient.byUSDAID[1258], .saturatedFat)
        XCTAssertEqual(Set(Nutrient.allCases.compactMap(\.usdaID)).count, Nutrient.allCases.compactMap(\.usdaID).count, "USDA ids must be unique")
        XCTAssertTrue(Nutrient.allCases.allSatisfy { !$0.displayName.isEmpty })
        XCTAssertEqual(Nutrient.sodium.dailyValue, 2300)
        XCTAssertNil(Nutrient.sugar.dailyValue)
    }

    func test_sumFlagsPartialData() {
        let a: NutrientAmounts = ["vitaminC": 10, "sodium": 100]
        let b: NutrientAmounts = ["sodium": 50]                       // doesn't list vitamin C
        let r = NutrientMath.sum([a, b])
        XCTAssertEqual(r.values["sodium"], 150)
        XCTAssertEqual(r.values["vitaminC"], 10)
        XCTAssertEqual(r.partial, ["vitaminC"])
        XCTAssertNil(r.values["zinc"], "nobody listed zinc: not listed, not 0")
        XCTAssertEqual(NutrientMath.scaled(a, by: 2)["sodium"], 200)
    }

    func test_percentDailyValue() {
        XCTAssertEqual(NutrientMath.percentDV(.sodium, ["sodium": 1150]), 50)
        XCTAssertNil(NutrientMath.percentDV(.sodium, [:]))
        XCTAssertNil(NutrientMath.percentDV(.sugar, ["sugar": 20]))   // no DV
    }
}

final class AIPhotoTests: XCTestCase {
    func test_cleanDropsBlankDuplicateAndBoundsPortions() {
        let items = [AIPhotoItem(name: "  Chicken breast ", estimatedGrams: 5000), AIPhotoItem(name: "chicken breast", estimatedGrams: 150),
                     AIPhotoItem(name: "", estimatedGrams: 100), AIPhotoItem(name: "Rice", barcode: "0 52000-33893 4", estimatedGrams: 0)]
        let out = AIPhoto.clean(items)
        XCTAssertEqual(out.map(\.name), ["Chicken breast", "Rice"])
        XCTAssertEqual(out[0].estimatedGrams, 2500)
        XCTAssertEqual(out[1].estimatedGrams, 1)
        XCTAssertEqual(out[1].barcode, "0520003389" + "34")
    }

    func test_implausibleMacroGuessesAreDiscarded() {
        let ok = AIPhotoItem(name: "Burger", estimatedGrams: 250, estimatedNutrition: Nutrition(kcal: 600, protein: 30, carbs: 45, fat: 33))   // 597 from macros
        let nonsense = AIPhotoItem(name: "Salad", estimatedGrams: 200, estimatedNutrition: Nutrition(kcal: 10, protein: 5, carbs: 5, fat: 80))
        let huge = AIPhotoItem(name: "Soup", estimatedGrams: 300, estimatedNutrition: Nutrition(kcal: 9000, protein: 0, carbs: 0, fat: 0))
        let out = AIPhoto.clean([ok, nonsense, huge])
        XCTAssertNotNil(out[0].estimatedNutrition)
        XCTAssertNil(out[1].estimatedNutrition)
        XCTAssertNil(out[2].estimatedNutrition)
    }
}

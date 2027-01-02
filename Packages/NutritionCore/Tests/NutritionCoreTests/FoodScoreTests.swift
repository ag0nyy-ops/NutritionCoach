import XCTest
@testable import NutritionCore

final class FoodScoreTests: XCTestCase {
    struct Row: Decodable {
        let name: String, n: [Double], generic: Bool
        let ingredients: String?, category: String?, added: Double?, lo: Int?, hi: Int?
        var input: ScoreInput {
            var micros: NutrientAmounts = [:]
            micros["addedSugar"] = added
            return ScoreInput(name: name, category: category ?? "",
                              per100g: Nutrition(kcal: n[0], protein: n[1], carbs: n[2], fat: n[3], fiber: n[4], sugar: n[5], sodiumMg: n[6], satFat: n[7]),
                              micros: micros, ingredients: ingredients, generic: generic)
        }
    }

    private func rows(_ file: String) throws -> [Row] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: file, withExtension: "json", subdirectory: "Golden"))
        return try JSONDecoder().decode([Row].self, from: Data(contentsOf: url))
    }

    private func line(_ r: Row, _ s: FoodScore) -> String {
        let why = s.reasons.prefix(5).map { "\($0.text)\($0.points == 0 ? "" : " \($0.points)")" }.joined(separator: "; ")
        let tag = s.basicNote != nil ? "cooking basic" : s.label?.rawValue ?? "-"
        return "SCORE \(s.value.map(String.init) ?? "--") | \(tag) | \(r.name) | \(s.confidence.rawValue) | \(why)" + (s.unrecognised.isEmpty ? "" : " | unknown: \(s.unrecognised.joined(separator: ", "))")
    }

    private func value(_ name: String, file: String = "score-tuned") throws -> Int {
        let r = try XCTUnwrap(try rows(file).first { $0.name == name }, name)
        return try XCTUnwrap(FoodScorer.score(r.input).value, name)
    }

    func test_tunedFoodsLandInTheirRanges() throws {
        for r in try rows("score-tuned") {
            let s = FoodScorer.score(r.input)
            print(line(r, s))
            guard let lo = r.lo, let hi = r.hi else { continue }
            let v = try XCTUnwrap(s.value, r.name)
            XCTAssertTrue((lo...hi).contains(v), "\(r.name): \(v), wanted \(lo)-\(hi)")
        }
    }

    /// Not tuned on and not asserted: printed so the scores can be read over.
    func test_printNewFoods() throws {
        print("SCORE ---- new foods ----")
        for r in try rows("score-new") {
            let s = FoodScorer.score(r.input)
            print(line(r, s))
            XCTAssertNotNil(s.value.map { _ in true } ?? (s.basicNote != nil ? true : nil), r.name)
        }
    }

    func test_orderingRules() throws {
        XCTAssertLessThan(try value("Potato chips"), try value("White sandwich bread"))
        XCTAssertLessThan(try value("Potato chips"), try value("100% whole wheat bread"))
        XCTAssertGreaterThan(try value("Canned black beans, drained and rinsed"), try value("Canned black beans"))
        XCTAssertLessThan(try value("70% ground beef"), 90)
        XCTAssertGreaterThanOrEqual(try value("90% lean ground beef"), 80)
    }

    func test_cookingBasicsGetNoLabel() throws {
        for name in ["Butter, salted", "Oil, olive, extra virgin", "Honey", "Table salt"] {
            let r = try XCTUnwrap(try rows("score-tuned").first { $0.name == name })
            let s = FoodScorer.score(r.input)
            XCTAssertNotNil(s.basicNote, name)
            XCTAssertNil(s.label, name)
        }
    }

    func test_harmlessIngredientsNeverMoveTheScore() throws {
        for name in ["White sandwich bread", "Cheerios", "Canned black beans", "Gatorade", "Plain nonfat greek yogurt"] {
            let r = try XCTUnwrap(try rows("score-tuned").first { $0.name == name })
            var longer = r.input
            longer.ingredients = "water, ascorbic acid, " + (r.ingredients ?? "") + ", citric acid, niacin, reduced iron, riboflavin, calcium carbonate, spices"
            XCTAssertEqual(FoodScorer.score(longer).value, FoodScorer.score(r.input).value, name)
        }
    }

    func test_noIngredientListGivesNoNumber() {
        let s = FoodScorer.score(ScoreInput(name: "Mystery snack", per100g: Nutrition(kcal: 400, protein: 5, carbs: 60, fat: 15)))
        XCTAssertNil(s.value)
        XCTAssertNil(s.label)
    }

    func test_unknownWordsLowerConfidenceAndAreNamed() {
        let s = FoodScorer.score(ScoreInput(name: "Odd bar", per100g: Nutrition(kcal: 300, protein: 5, carbs: 40, fat: 10),
                                            ingredients: "oats, zorbium, flimflam extract, glorpine"))
        XCTAssertEqual(s.unrecognised, ["zorbium", "flimflam extract", "glorpine"])
        XCTAssertEqual(s.confidence, .low)
    }

    func test_avoidOverrideSaysWhy() throws {
        let pb = try XCTUnwrap(try rows("score-tuned").first { $0.name == "Natural peanut butter" })
        let allergy = FoodScorer.score(pb.input, profile: ScoreProfile(tags: ["allergy_peanut"]))
        XCTAssertLessThanOrEqual(try XCTUnwrap(allergy.value), 9)
        XCTAssertEqual(allergy.label, .avoid)
        XCTAssertTrue(allergy.avoidReason?.contains("peanut") == true)
        let soda = try XCTUnwrap(try rows("score-tuned").first { $0.name == "Diet Coke" })
        XCTAssertEqual(FoodScorer.score(soda.input, profile: ScoreProfile(tags: ["pku"])).label, .avoid)
        let cheese = try XCTUnwrap(try rows("score-tuned").first { $0.name == "Cheddar cheese" })
        XCTAssertEqual(FoodScorer.score(cheese.input, profile: ScoreProfile(words: ["milk"])).label, .avoid)
        XCTAssertNotEqual(FoodScorer.score(cheese.input).label, .avoid)
    }

    func test_labelParsing() {
        let l = IngredientLabel("Ingredients: Enriched flour (wheat flour, niacin), sugar, contains 2% or less of: salt, yeast. Contains: wheat. May contain milk.")
        XCTAssertEqual(l.items.map(\.text), ["Enriched flour", "sugar", "salt", "yeast"])
        XCTAssertEqual(l.items[0].parts.map(\.text), ["wheat flour", "niacin"])
        XCTAssertEqual(l.items.map(\.minor), [false, false, true, true])
        XCTAssertTrue(l.contains.lowercased().contains("wheat"))
        XCTAssertTrue(l.mayContain.lowercased().contains("milk"))
        XCTAssertEqual(IngredientBase.bundled.matches("soy lecithin").ids, ["soy-lecithin"])
        XCTAssertGreaterThan(IngredientBase.bundled.ingredients.count, 200)
    }

    func test_mainDifferenceBetweenTwo() {
        let a = FoodScore(value: 60, reasons: [.init(text: "Good fiber", points: 12), .init(text: "Salt", points: -4)])
        let b = FoodScore(value: 30, reasons: [.init(text: "Added sugar", points: -24), .init(text: "Salt", points: -6)])
        XCTAssertEqual(a.mainDifference(from: b), "Added sugar")
        XCTAssertNil(a.mainDifference(from: a))
    }

    func test_ingredientSummary() {
        let s = IngredientSummary(label: "whole grain oats, sugar, canola oil, corn syrup, thiamine mononitrate, dextrose, zorbium, red 40")
        XCTAssertEqual(s.total, 6)                                   // the three sugars count as one
        XCTAssertEqual(s.worth.count, 3)
        XCTAssertEqual(s.worth.first?.title, "Added sugar under 3 names")
        XCTAssertTrue(s.worth.contains { $0.title.contains("Red 40") })
        XCTAssertTrue(s.others.contains { $0.title.contains("vitamin B1") })
        XCTAssertEqual(s.unknown, ["zorbium"])
        XCTAssertEqual(IngredientSummary(label: "peanuts", tags: ["allergy_peanut"]).worth.first?.tone, .bad)
        XCTAssertEqual(IngredientSummary(label: "apples").headline, "1 ingredient, 1 worth knowing")
    }

    func test_labelCutoffs() {
        XCTAssertEqual([95, 90, 89, 80, 79, 60, 59, 40, 39, 20, 19, 10, 9].map { ScoreLabel($0) },
                       [.amazing, .amazing, .great, .great, .good, .good, .okay, .okay, .couldBeBetter, .couldBeBetter, .wouldntRecommend, .wouldntRecommend, .avoid])
    }
}

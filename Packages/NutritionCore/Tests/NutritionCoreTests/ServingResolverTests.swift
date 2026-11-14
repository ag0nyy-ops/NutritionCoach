import XCTest
@testable import NutritionCore

/// The serving a food defaults to, from any source. Strings and portion rows below are real: USDA FoodData Central
/// (Branded `householdServingFullText`, SR Legacy / FNDDS / Foundation `foodPortions`) and Open Food Facts `serving_size`.
final class ServingResolverTests: XCTestCase {
    // MARK: household strings (table)

    /// text -> quantity, unit, grams the text states, millilitres the text states. A zero quantity means "not a measure".
    static let household: [(String, Double, String, Double?, Double?)] = [
        ("1 ONZ", 1.0, "oz", 28.349523125, nil),
        ("1/4 cup", 0.25, "cup", nil, nil),
        ("1 oz", 1.0, "oz", 28.349523125, nil),
        ("1 link", 1.0, "link", nil, nil),
        ("2 Tbsp", 2.0, "tbsp", nil, nil),
        ("1 SLICE", 1.0, "slice", nil, nil),
        ("2 cup", 2.0, "cup", nil, nil),
        ("about 17 crisps", 17.0, "crisp", nil, nil),
        ("10 CRISPS", 10.0, "crisp", nil, nil),
        ("0.33 cup", 0.33, "cup", nil, nil),
        ("1.6 ONZ", 1.6, "oz", 45.35923700000001, nil),
        ("4 pieces (152g)", 4.0, "piece", 152.0, nil),
        ("1/4 Cup (64g)", 0.25, "cup", 64.0, nil),
        ("1 INCH CUBE", 1.0, "inch cube", nil, nil),
        ("1 grilled link", 1.0, "grilled link", nil, nil),
        ("1 Cooked Link", 1.0, "cooked link", nil, nil),
        ("about 1 cube", 1.0, "cube", nil, nil),
        ("46 CRACKERS", 46.0, "cracker", nil, nil),
        ("2 1/2 cup", 2.5, "cup", nil, nil),
        ("2.25 CUPS | ABOUT", 2.25, "cup", nil, nil),
        ("About 1-3/4 Cups", 1.75, "cup", nil, nil),
        ("2 1/4 cup", 2.25, "cup", nil, nil),
        ("1 biscuit (55g) & 1/4 tsp garlic herb blend (0.6g)", 1.0, "biscuit", 55.0, nil),
        ("1 sandwich", 1.0, "sandwich", nil, nil),
        ("2 LINKS", 2.0, "link", nil, nil),
        ("About 48 pieces", 48.0, "piece", nil, nil),
        ("1 Stic", 1.0, "stick", nil, nil),
        ("1 POUCH", 1.0, "pouch", nil, nil),
        ("2-2/3 cup", 2.6666666666666665, "cup", nil, nil),
        ("2 CUPS | ABOUT", 2.0, "cup", nil, nil),
        ("10.8g", 10.8, "g", 10.8, nil),
        ("320 g", 320.0, "g", 320.0, nil),
        ("100g", 100.0, "g", 100.0, nil),
        ("1 cookie (10,8 g)", 1.0, "cookie", 10.8, nil),
        ("27 g (1 tranche)", 27.0, "g", 27.0, nil),
        ("21.5 g (Portion)", 21.5, "g", 21.5, nil),
        ("33,3g", 33.3, "g", 33.3, nil),
        ("14.7", 0, "", nil, nil),
        ("100 ml", 100.0, "ml", nil, 100.0),
        ("1 Bag", 1.0, "bag", nil, nil),
        ("1 biscotto (8.5 g)", 1.0, "biscotto", 8.5, nil),
        ("16,7 g; 1 biscuit", 16.7, "g", 16.7, nil),
        ("1 finger (16 g)", 1.0, "finger", 16.0, nil),
        ("35 g (1 gâteau)", 35.0, "g", 35.0, nil),
        ("2 cookies 29 g", 2.0, "cookie", 29.0, nil),
        ("30 g (3 biscuits)", 30.0, "g", 30.0, nil),
        ("31.3 g, 2 biscuits", 31.3, "g", 31.3, nil),
        ("320     g", 320.0, "g", 320.0, nil),
        ("1 serving (325 g)", 1.0, "serving", 325.0, nil),
        ("1 shake (325 ml)", 1.0, "shake", nil, 325.0),
        ("cup (4.86 large eggs)", 1.0, "cup", nil, nil),
        ("extra large", 1.0, "extra large", nil, nil),
        ("NLEA serving", 1.0, "serving", nil, nil),
        ("large (8\" to 8-7/8\" long)", 1.0, "large", nil, nil),
        ("cup, sliced", 1.0, "cup", nil, nil),
        ("slice crust not eaten", 1.0, "slice", nil, nil),
        ("slice, very thin", 1.0, "slice", nil, nil),
        ("cracker square", 1.0, "cracker square", nil, nil),
        ("crackers square (1 serving)", 1.0, "cracker square", nil, nil),
        ("tablespoon", 1.0, "tbsp", nil, nil),
        ("pat (1\" sq, 1/3\" high)", 1.0, "pat", nil, nil),
        ("package (10 oz)", 1.0, "package", 283.49523125, nil),
        ("item 7.6 oz", 1.0, "item", 215.45637575, nil),
        ("avocado, NS as to Florida or California", 1.0, "avocado", nil, nil),
        ("medium bagel (3-1/2\" to 4\" dia)", 1.0, "medium bagel", nil, nil),
        ("potato medium", 1.0, "potato medium", nil, nil),
        ("serving 1 cube", 1.0, "cube", nil, nil),
        ("serving packet", 1.0, "packet", nil, nil),
        ("fl oz", 1.0, "fl oz", nil, 29.5735),
        ("quart", 1.0, "quart", nil, nil),
        ("1 egg", 1.0, "egg", nil, nil),
        ("Quantity not specified", 1.0, "serving", nil, nil),
        ("1 piece, medium pizza", 1.0, "piece", nil, nil),
        ("1 medium pizza (11-12\" diameter)", 1.0, "medium pizza", nil, nil),
        ("1 large or thick slice", 1.0, "large or thick slice", nil, nil),
        ("1 cup, cooked, diced", 1.0, "cup", nil, nil),
        ("1 oz, cooked", 1.0, "oz", 28.349523125, nil),
        ("1 5.3 oz container", 1.0, "5.3 oz container", nil, nil),
        ("1 cup (1/2\" cubes)", 1.0, "cup", nil, nil),
        ("1 fl oz", 1.0, "fl oz", nil, 29.5735),
        ("1 packet, dry, yields", 1.0, "packet", nil, nil),
        ("½ cup", 0.5, "cup", nil, nil),
        ("1 ½ cups", 1.5, "cup", nil, nil),
        ("2-3 pieces", 2.5, "piece", nil, nil),
        ("3 to 4 wings", 3.5, "wing", nil, nil),
        ("8 fl oz (240 mL)", 8.0, "fl oz", nil, 240.0),
        ("1 can (12 fl oz)", 1.0, "can", nil, 354.882),
        ("1 bar (1.5 oz)", 1.0, "bar", 42.5242846875, nil),
        ("55 g (2 oz)", 55.0, "g", 55.0, nil),
        ("3 oz (85g/about 1/2 cup)", 3.0, "oz", 85.0, nil),
        ("one bar", 1.0, "bar", nil, nil),
        ("12 fl. oz.", 12.0, "fl oz", nil, 354.882),
        ("1 Tbsp. (15ml)", 1.0, "tbsp", nil, 15.0),
        ("6 fl oz", 6.0, "fl oz", nil, 177.441),
        ("0.5 cup (120 ml)", 0.5, "cup", nil, 120.0),
        ("3/4 cup (30g)", 0.75, "cup", 30.0, nil),
        ("2 tbsp (32 g)", 2.0, "tbsp", 32.0, nil),
        ("1 bottle", 1.0, "bottle", nil, nil),
        ("5 pieces (40 g)", 5.0, "piece", 40.0, nil),
    ]

    func test_householdStringsTable() {
        XCTAssertGreaterThanOrEqual(Self.household.count, 50)
        for (text, qty, unit, grams, ml) in Self.household {
            guard let h = HouseholdMeasure.parse(text) else { XCTAssertEqual(qty, 0, "\(text) should parse"); continue }
            XCTAssertEqual(h.quantity, qty, accuracy: 0.001, text)
            XCTAssertEqual(h.unit, unit, text)
            XCTAssertEqual(h.grams ?? -1, grams ?? -1, accuracy: 0.01, "grams of \(text)")
            XCTAssertEqual(h.milliliters ?? -1, ml ?? -1, accuracy: 0.01, "ml of \(text)")
        }
    }

    func test_aboutAndRangesAreMarkedApproximate() {
        for t in ["about 17 crisps", "2.25 CUPS | ABOUT", "About 1-3/4 Cups", "2-3 pieces", "3 to 4 wings"] { XCTAssertEqual(HouseholdMeasure.parse(t)?.approximate, true, t) }
        XCTAssertEqual(HouseholdMeasure.parse("1-3/4 cups")?.quantity, 1.75)          // a mixed number, not a range
        XCTAssertEqual(HouseholdMeasure.parse("2-3 pieces")?.quantity, 2.5)           // a range: its midpoint
    }

    func test_cupsAndSpoonsNeverBecomeGramsOrMillilitres() {
        for t in ["1 cup", "2 Tbsp", "1/4 cup", "1 tsp", "2 1/2 cup"] {
            let h = HouseholdMeasure.parse(t)
            XCTAssertNil(h?.grams, t); XCTAssertNil(h?.milliliters, t)
        }
        // a cup with no weight from the source cannot be a serving: it falls back to per 100 g
        XCTAssertEqual(ServingResolver.resolve(.openFoodFacts(servingSize: "1 cup", servingQuantity: nil)).serving, .per100g)
        XCTAssertEqual(ServingResolver.resolve(.usdaBranded(servingSize: 0, servingSizeUnit: "g", householdServingFullText: "1 cup")).serving, .per100g)
    }

    // MARK: labeled servings

    func test_usdaBrandedLabels() {
        let cases: [(Double, String, String, String, Double)] = [
            (28, "g", "1 ONZ", "1 oz (28 g)", 28), (28, "GRM", "about 17 crisps", "17 crisps (28 g)", 28), (30, "g", "1/4 cup", "1/4 cup (30 g)", 30),
            (240, "ml", "8 fl oz", "8 fl oz (240 ml)", 240), (355, "MLT", "1 can", "1 can (355 ml)", 355), (85, "g", "11 pieces", "11 pieces (85 g)", 85),
            (84, "g", "3 oz", "3 oz (84 g)", 84), (28000, "MG", "1 oz", "1 oz (28 g)", 28), (113, "g", "", "113 g", 113), (64, "g", "1/4 Cup (64g)", "1/4 cup (64 g)", 64),
            (140, "g", "2.25 CUPS | ABOUT", "2 1/4 cups (140 g)", 140), (55.6, "g", "1 biscuit (55g) & 1/4 tsp garlic herb blend (0.6g)", "1 biscuit (56 g)", 55.6),
            (215, "g", "1 sandwich", "1 sandwich (215 g)", 215), (40, "g", "2 LINKS", "2 links (40 g)", 40), (21, "g", "1 SLICE", "1 slice (21 g)", 21),
        ]
        for (size, unit, text, label, grams) in cases {
            let s = ServingResolver.resolve(.usdaBranded(servingSize: size, servingSizeUnit: unit, householdServingFullText: text)).serving
            XCTAssertEqual(s.label, label, text); XCTAssertEqual(s.grams, grams, accuracy: 1e-9, text)
        }
    }

    func test_openFoodFactsLabels() {
        let cases: [(String?, Double?, String, Double)] = [
            ("1 serving (325 g)", 325, "1 serving (325 g)", 325), ("1 shake (325 ml)", 325, "1 shake (325 ml)", 325), ("30 g (3 biscuits)", 30, "3 biscuits (30 g)", 30),
            ("16,7 g; 1 biscuit", 16.7, "1 biscuit (16.7 g)", 16.7), ("27 g (1 tranche)", 27, "1 tranche (27 g)", 27), ("100g", 100, "100 g", 100),
            ("1 cookie (10,8 g)", nil, "1 cookie (10.8 g)", 10.8), ("250ml", nil, "250 ml", 250), ("2 cookies 29 g", nil, "2 cookies (29 g)", 29),
            ("8 fl oz (240 mL)", nil, "8 fl oz (240 ml)", 240), ("", 40, "40 g", 40),
            // nothing usable: the last resort, shown explicitly
            ("1 Bag", nil, "per 100 g", 100), ("14.7", nil, "per 100 g", 100), ("1 cup", nil, "per 100 g", 100), (nil, nil, "per 100 g", 100),
        ]
        for (text, q, label, grams) in cases {
            let s = ServingResolver.resolve(.openFoodFacts(servingSize: text, servingQuantity: q)).serving
            XCTAssertEqual(s.label, label, text ?? "nil"); XCTAssertEqual(s.grams, grams, accuracy: 1e-9, text ?? "nil")
        }
    }

    func test_customFoodKeepsItsDescription() {
        XCTAssertEqual(ServingResolver.resolve(.custom(grams: 60, label: "1 bar")).serving, Serving(label: "1 bar (60 g)", grams: 60, unit: "bar", quantity: 1))
        XCTAssertEqual(ServingResolver.resolve(.custom(grams: 60, label: nil)).serving.label, "60 g")
        XCTAssertEqual(ServingResolver.resolve(.custom(grams: nil, label: nil)).serving, .per100g)
    }

    // MARK: USDA portions

    func test_defaultServingForRealFoods() {
        let expected: [String: String] = [
            "Egg, whole, raw, fresh": "1 medium (44 g)", "Bananas, raw": "1 medium (118 g)",
            "Bread, white, commercially prepared (includes soft bread crumbs)": "1 slice (29 g)",
            "Rice, white, long-grain, regular, enriched, cooked": "1 cup (158 g)", "Milk, whole, 3.25% milkfat, with added vitamin D": "1 cup (244 g)",
            "Crackers, saltines (includes oyster, soda, soup)": "5 crackers (14.9 g)", "Oil, olive, salad or cooking": "1 tbsp (13.5 g)",
            "Butter, salted": "1 pat (5 g)", "Apples, raw, with skin (Includes foods for USDA's Food Distribution Program)": "1 medium (182 g)",
            "Spinach, raw": "1 cup (30 g)", "McDONALD'S, BIG MAC": "1 item (219 g)", "Avocados, raw, all commercial varieties": "1 avocado (201 g)",
            "Bagels, plain, enriched, with calcium propionate (includes onion, poppy, sesame)": "1 medium bagel (105 g)",
            "Potatoes, baked, flesh and skin, without salt": "1 potato medium (173 g)", "Sugars, granulated": "1 packet (2.8 g)",
            "Egg, whole, raw": "1 egg (50 g)", "Cheeseburger (McDonalds)": "1 cheeseburger (110 g)",
            "Pizza, cheese, from restaurant or fast food, medium crust": "1 piece (119 g)",
            "Chicken breast, grilled without sauce, skin not eaten": "1 medium breast (120 g)",
            "Oatmeal, regular or quick, made with water, no added fat": "1 serving (240 g)", "Yogurt, Greek, nonfat milk, plain": "1 serving (150 g)",
            "Nectarines, raw": "1 serving (140 g)", "Eggs, Grade A, Large, egg whole": "1 egg, whole without shell (50 g)", "Cheese, parmesan, grated": "1 serving (5 g)",
        ]
        XCTAssertEqual(expected.count, RealPortions.foods.count)
        for (name, kcal, portions) in RealPortions.foods {
            let r = ServingResolver.resolve(.usdaPortions(portions, kcalPer100g: kcal))
            XCTAssertEqual(r.serving.label, expected[name], name)
            XCTAssertFalse(r.alternates.contains(r.serving), name)
            XCTAssertTrue(([r.serving] + r.alternates).allSatisfy { $0.grams > 0 && !$0.isPer100g }, name)
        }
    }

    func test_bareGramRowsAndWeightlessRowsAreSkipped() {
        let r = ServingResolver.resolve(.usdaPortions([RealPortions.P(1, "undetermined", "g", nil, 1, 1), RealPortions.P(100, "undetermined", "g", nil, 100, 2),
                                                       RealPortions.P(1, "undetermined", "cup", nil, 0, 3)]))
        XCTAssertEqual(r.serving, .per100g); XCTAssertTrue(r.alternates.isEmpty)
        XCTAssertEqual(r.serving.label, "per 100 g")
    }

    func test_priority_lastUsedThenLabelThenPortionsThen100g() {
        let cup = RealPortions.P(1, "undetermined", "cup", nil, 158, 1)
        let last = Serving(label: "1 bowl (300 g)", grams: 300, unit: "bowl", quantity: 1)
        var facts = ServingFacts(labelSize: 45, labelUnit: "g", household: "1/4 cup", portions: [cup])
        XCTAssertEqual(ServingResolver.resolve(facts, lastUsed: last).serving, last)                     // 1. what you used last for this food
        XCTAssertEqual(ServingResolver.resolve(facts, lastUsed: last).alternates.map(\.label), ["1/4 cup (45 g)", "1 cup (158 g)"])
        XCTAssertEqual(ServingResolver.resolve(facts).serving.label, "1/4 cup (45 g)")                   // 2. the label
        facts.labelSize = nil; facts.household = nil
        XCTAssertEqual(ServingResolver.resolve(facts).serving.label, "1 cup (158 g)")                    // 3. a portion from the source
        facts.portions = []
        XCTAssertEqual(ServingResolver.resolve(facts).serving, .per100g)                                 // 4. the last resort
    }

    func test_householdPortionsBeatCountsBeatPlainMeasures() {
        func score(_ t: String, _ g: Double) -> Double { ServingResolver.score(HouseholdMeasure.parse(t)!, grams: g, kcalPer100g: nil) }
        XCTAssertGreaterThan(score("1 slice", 28), score("5 crackers", 15))
        XCTAssertGreaterThan(score("1 medium", 118), score("1 large", 136))
        XCTAssertGreaterThan(score("1 serving", 85), score("3 oz", 85))
        XCTAssertGreaterThan(score("5 crackers", 15), score("0.5 oz", 14))
        XCTAssertGreaterThan(score("1 oz", 28), score("1 cup", 132))
        XCTAssertGreaterThan(score("1 cup", 240), score("1 quart", 976))
        XCTAssertGreaterThan(score("1 cup", 30), score("1 leaf", 10))
    }

    // MARK: quantity-prefixed queries

    func test_quantityPrefixedQueries() {
        let cases: [(String, Double, DescribedUnit?, String)] = [
            ("2 eggs", 2, nil, "eggs"), ("6 oz chicken breast", 6, .ounce, "chicken breast"), ("200g rice", 200, .gram, "rice"), ("1.5 cups milk", 1.5, .cup, "milk"),
            ("half cup oats", 0.5, .cup, "oats"), ("3 slices bread", 3, .slice, "bread"), ("1 lb ground beef", 1, .pound, "ground beef"),
            ("2 tbsp peanut butter", 2, .tablespoon, "peanut butter"), ("4 pieces sushi", 4, .piece, "sushi"), ("dozen eggs", 12, nil, "eggs"),
        ]
        for (text, q, unit, query) in cases { XCTAssertEqual(QuantityQuery.parse(text), QuantityQuery(quantity: q, unit: unit, query: query), text) }
        // numbers that are part of a name, barcodes, and plain queries are left alone
        for text in ["7 up", "2% milk", "5 hour energy", "three musketeers", "chicken breast", "a banana", "two good yogurt", "12 grain bread", "0123456789012",
                     "100 grand", "half and half", "2", "eggs 2", "one bar", "3 bean salad", "five guys burger"] { XCTAssertNil(QuantityQuery.parse(text), text) }
    }

    func test_applyingAQuantityToAServing() throws {
        func food(_ name: String) -> ResolvedServing { let f = RealPortions.foods.first { $0.0 == name }!; return ServingResolver.resolve(.usdaPortions(f.2, kcalPer100g: f.1)) }
        func apply(_ text: String, _ r: ResolvedServing) -> AppliedQuantity? { QuantityQuery.parse(text).flatMap { ServingResolver.apply($0, to: r) } }

        let eggs = try XCTUnwrap(apply("2 eggs", food("Egg, whole, raw")))                               // "1 egg (50 g)" x 2
        XCTAssertEqual(eggs.serving.label, "1 egg (50 g)"); XCTAssertEqual(eggs.unit, .servings); XCTAssertEqual(eggs.amount, 2); XCTAssertEqual(eggs.grams, 100, accuracy: 1e-9)

        let chicken = try XCTUnwrap(apply("6 oz chicken breast", food("Chicken breast, grilled without sauce, skin not eaten")))
        XCTAssertEqual(chicken.unit, .ounces); XCTAssertEqual(chicken.amount, 6); XCTAssertEqual(chicken.grams, 6 * Mass.gramsPerOunce, accuracy: 1e-9)   // mass is exact

        let bread = try XCTUnwrap(apply("3 slices bread", food("Bread, white, commercially prepared (includes soft bread crumbs)")))
        XCTAssertEqual(bread.grams, 87, accuracy: 1e-9)

        let crackers = try XCTUnwrap(apply("10 crackers", food("Crackers, saltines (includes oyster, soda, soup)")))   // the serving is 5 crackers
        XCTAssertEqual(crackers.amount, 2, accuracy: 1e-9); XCTAssertEqual(crackers.grams, 29.8, accuracy: 1e-9)

        // volume: only through a volume portion the source weighed. Milk has "1 cup (244 g)"; 2 tbsp of oil uses its tbsp row; half a cup uses the cup row.
        XCTAssertEqual(try XCTUnwrap(apply("1.5 cups milk", food("Milk, whole, 3.25% milkfat, with added vitamin D"))).grams, 366, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(apply("2 tbsp olive oil", food("Oil, olive, salad or cooking"))).grams, 27, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(apply("half cup rice", food("Rice, white, long-grain, regular, enriched, cooked"))).grams, 79, accuracy: 1e-9)
        // a banana has no plain volume row worth using for "1 cup banana"? it does ("1 cup, sliced"); a Big Mac does not, so the amount is not applied
        XCTAssertNil(apply("1 cup big mac", food("McDONALD'S, BIG MAC")))
        XCTAssertNil(apply("2 cups chips", ResolvedServing(serving: Serving(quantity: 17, unit: "crisp", grams: 28), alternates: [])))
        // grams always work, even on the per-100 g fallback; a count does not apply to it
        XCTAssertEqual(apply("250 g rice", ResolvedServing(serving: .per100g, alternates: []))?.grams, 250)
        XCTAssertNil(apply("2 eggs", ResolvedServing(serving: .per100g, alternates: [])))
        // a count against a weighed serving multiplies the serving
        XCTAssertEqual(apply("2 burgers", ResolvedServing(serving: Serving(quantity: 4, unit: "oz", grams: 113), alternates: []))?.grams, 226)
    }

    func test_fractionAndPluralFormatting() {
        XCTAssertEqual(Serving.fraction(0.25), "1/4"); XCTAssertEqual(Serving.fraction(0.33), "1/3"); XCTAssertEqual(Serving.fraction(2.5), "2 1/2")
        XCTAssertEqual(Serving.fraction(2.6667), "2 2/3"); XCTAssertEqual(Serving.fraction(17), "17"); XCTAssertEqual(Serving.fraction(1.6), "1.6")
        XCTAssertEqual(Serving(quantity: 2, unit: "sandwich", grams: 300).label, "2 sandwiches (300 g)")
        XCTAssertEqual(Serving(quantity: 3, unit: "patty", grams: 120).label, "3 patties (120 g)")
        XCTAssertEqual(Serving(quantity: 3, unit: "oz", grams: 84).label, "3 oz (84 g)")
        XCTAssertEqual(Serving(quantity: 1, unit: "sandwich", grams: 215).label, "1 sandwich (215 g)")
    }
}

enum RealPortions {
    static func P(_ a: Double?, _ u: String?, _ m: String?, _ t: String?, _ g: Double, _ r: Int) -> FoodPortionInfo { FoodPortionInfo(amount: a, unit: u, modifier: m, text: t, gramWeight: g, rank: r) }
    /// Real `foodPortions` rows from USDA FoodData Central (SR Legacy 2018-04, FNDDS 2021-2023, Foundation 2026-10): description, kcal per 100 g, portions.
    static let foods: [(String, Double, [FoodPortionInfo])] = [
        ("Egg, whole, raw, fresh", 143, [P(1.0, "undetermined", "cup (4.86 large eggs)", nil, 243.0, 5), P(1.0, "undetermined", "medium", nil, 44.0, 6), P(1.0, "undetermined", "extra large", nil, 56.0, 2), P(1.0, "undetermined", "small", nil, 38.0, 7), P(1.0, "undetermined", "jumbo", nil, 63.0, 3), P(1.0, "undetermined", "large", nil, 50.0, 1)]),
        ("Bananas, raw", 89.0, [P(1.0, "undetermined", "NLEA serving", nil, 126.0, 8), P(1.0, "undetermined", "extra large (9\" or longer)", nil, 152.0, 7), P(1.0, "undetermined", "large (8\" to 8-7/8\" long)", nil, 136.0, 6), P(1.0, "undetermined", "cup, sliced", nil, 150.0, 2), P(1.0, "undetermined", "small (6\" to 6-7/8\" long)", nil, 101.0, 4), P(1.0, "undetermined", "extra small (less than 6\" long)", nil, 81.0, 3), P(1.0, "undetermined", "medium (7\" to 7-7/8\" long)", nil, 118.0, 5), P(1.0, "undetermined", "cup, mashed", nil, 225.0, 1)]),
        ("Bread, white, commercially prepared (includes soft bread crumbs)", 266, [P(1.0, "undetermined", "slice", nil, 29.0, 1), P(1.0, "undetermined", "slice crust not eaten", nil, 12.0, 7), P(1.0, "undetermined", "cup, cubes", nil, 35.0, 4), P(1.0, "undetermined", "cup, crumbs", nil, 45.0, 3), P(1.0, "undetermined", "slice, thin", nil, 20.0, 8), P(1.0, "undetermined", "slice, very thin", nil, 15.0, 10), P(1.0, "undetermined", "slice", nil, 25.0, 6), P(1.0, "undetermined", "slice, large", nil, 30.0, 5), P(1.0, "undetermined", "slice thin, crust not eaten", nil, 9.0, 9), P(1.0, "undetermined", "oz", nil, 28.35, 2)]),
        ("Rice, white, long-grain, regular, enriched, cooked", 130, [P(1.0, "undetermined", "cup", nil, 158.0, 1)]),
        ("Milk, whole, 3.25% milkfat, with added vitamin D", 61.0, [P(1.0, "undetermined", "fl oz", nil, 30.5, 2), P(1.0, "undetermined", "cup", nil, 244.0, 1), P(1.0, "undetermined", "tbsp", nil, 15.0, 3), P(1.0, "undetermined", "quart", nil, 976.0, 4)]),
        ("Crackers, saltines (includes oyster, soda, soup)", 418, [P(1.0, "undetermined", "cracker square", nil, 3.0, 5), P(1.0, "undetermined", "cup oyster crackers", nil, 45.0, 9), P(5.0, "undetermined", "crackers", nil, 14.9, 1), P(1.0, "undetermined", "cup, crushed", nil, 70.0, 3), P(5.0, "undetermined", "crackers square (1 serving)", nil, 15.0, 4), P(1.0, "undetermined", "cracker, round large", nil, 10.0, 6), P(0.5, "undetermined", "oz", nil, 14.2, 2), P(1.0, "undetermined", "cracker, oyster", nil, 1.0, 7), P(1.0, "undetermined", "cracker, rectangle", nil, 6.0, 8)]),
        ("Oil, olive, salad or cooking", 884, [P(1.0, "undetermined", "tablespoon", nil, 13.5, 1), P(1.0, "undetermined", "tsp", nil, 4.5, 3), P(1.0, "undetermined", "cup", nil, 216.0, 2)]),
        ("Butter, salted", 717, [P(1.0, "undetermined", "pat (1\" sq, 1/3\" high)", nil, 5.0, 1), P(1.0, "undetermined", "stick", nil, 113.0, 4), P(1.0, "undetermined", "cup", nil, 227.0, 3), P(1.0, "undetermined", "tbsp", nil, 14.2, 2)]),
        ("Apples, raw, with skin (Includes foods for USDA's Food Distribution Program)", 52.0, [P(1.0, "undetermined", "cup slices", nil, 109.0, 2), P(1.0, "undetermined", "medium (3\" dia)", nil, 182.0, 4), P(1.0, "undetermined", "small (2-3/4\" dia)", nil, 149.0, 5), P(1.0, "undetermined", "NLEA serving", nil, 242.0, 7), P(1.0, "undetermined", "cup, quartered or chopped", nil, 125.0, 1), P(1.0, "undetermined", "extra small (2-1/2\" dia)", nil, 101.0, 6), P(1.0, "undetermined", "large (3-1/4\" dia)", nil, 223.0, 3)]),
        ("Spinach, raw", 23.0, [P(1.0, "undetermined", "bunch", nil, 340.0, 2), P(1.0, "undetermined", "leaf", nil, 10.0, 3), P(1.0, "undetermined", "cup", nil, 30.0, 1), P(1.0, "undetermined", "package (10 oz)", nil, 284.0, 4)]),
        ("McDONALD'S, BIG MAC", 257, [P(1.0, "undetermined", "item 7.6 oz", nil, 219.0, 1)]),
        ("Avocados, raw, all commercial varieties", 160, [P(1.0, "undetermined", "cup, pureed", nil, 230.0, 2), P(1.0, "undetermined", "cup, cubes", nil, 150.0, 1), P(1.0, "undetermined", "cup, sliced", nil, 146.0, 3), P(1.0, "undetermined", "NLEA Serving", nil, 50.0, 5), P(1.0, "undetermined", "avocado, NS as to Florida or California", nil, 201.0, 4)]),
        ("Bagels, plain, enriched, with calcium propionate (includes onion, poppy, sesame)", 264, [P(1.0, "undetermined", "medium bagel (3-1/2\" to 4\" dia)", nil, 105.0, 4), P(1.0, "undetermined", "oz", nil, 28.35, 6), P(1.0, "undetermined", "large bagel (4-1/2\")", nil, 131.0, 5), P(1.0, "undetermined", "mini bagel (2-1/2\" dia)", nil, 26.0, 2), P(1.0, "undetermined", "small bagel (3\" dia)", nil, 69.0, 3), P(1.0, "undetermined", "bagel", nil, 99.0, 1)]),
        ("Potatoes, baked, flesh and skin, without salt", 93.0, [P(1.0, "undetermined", "NLEA serving", nil, 148.0, 1), P(1.0, "undetermined", "potato large", nil, 299.0, 2), P(1.0, "undetermined", "potato medium", nil, 173.0, 3), P(1.0, "undetermined", "potato small", nil, 138.0, 4)]),
        ("Sugars, granulated", 387, [P(1.0, "undetermined", "cup", nil, 200.0, 3), P(1.0, "undetermined", "serving 1 cube", nil, 2.3, 4), P(1.0, "undetermined", "tsp", nil, 4.2, 2), P(1.0, "undetermined", "serving packet", nil, 2.8, 1)]),
        ("Egg, whole, raw", 143, [P(nil, "undetermined", "60710", "1 egg", 50, 1), P(nil, "undetermined", "90000", "Quantity not specified", 50, 3), P(nil, "undetermined", "10205", "1 cup", 245, 2)]),
        ("Cheeseburger (McDonalds)", 270, [P(nil, "undetermined", "90000", "Quantity not specified", 110, 2), P(nil, "undetermined", "60547", "1 cheeseburger", 110, 1)]),
        ("Pizza, cheese, from restaurant or fast food, medium crust", 266, [P(nil, "undetermined", "64369", "1 piece, medium pizza", 86, 3), P(nil, "undetermined", "90000", "Quantity not specified", 238, 12), P(nil, "undetermined", "64365", "1 medium pizza (11-12\" diameter)", 691, 8), P(nil, "undetermined", "64368", "1 piece, small pizza", 80, 2), P(nil, "undetermined", "63542", "1 piece, NFS", 119, 1), P(nil, "undetermined", "64370", "1 piece, large pizza", 119, 4), P(nil, "undetermined", "64363", "1 personal size pizza (5-7\" diameter)", 175, 6), P(nil, "undetermined", "64366", "1 large pizza (13-15\" diameter)", 954, 9), P(nil, "undetermined", "64367", "1 extra-large pizza (16-18\" diameter)", 1278, 10), P(nil, "undetermined", "64417", "1 piece, extra-large pizza", 128, 5), P(nil, "undetermined", "52000", "1 surface inch", 6.2, 11), P(nil, "undetermined", "64364", "1 small pizza (8-10\" diameter)", 480, 7)]),
        ("Chicken breast, grilled without sauce, skin not eaten", 176, [P(nil, "undetermined", "64699", "1 medium breast", 120, 3), P(nil, "undetermined", "61039", "1 large or thick slice", 85, 7), P(nil, "undetermined", "64698", "1 small breast", 105, 2), P(nil, "undetermined", "10049", "1 cup, cooked, diced", 135, 1), P(nil, "undetermined", "90000", "Quantity not specified", 120, 10), P(nil, "undetermined", "40040", "1 oz, cooked", 28.35, 8), P(nil, "undetermined", "60453", "1 breast quarter (yield after cooking, bone removed)", 155, 9), P(nil, "undetermined", "64700", "1 large breast", 135, 4), P(nil, "undetermined", "62138", "1 small or thin slice", 30, 5), P(nil, "undetermined", "61398", "1 medium slice", 60, 6)]),
        ("Oatmeal, regular or quick, made with water, no added fat", 64.0, [P(nil, "undetermined", "40049", "1 oz, dry, yields", 170, 3), P(nil, "undetermined", "10074", "1 cup, dry, yields", 485, 2), P(nil, "undetermined", "90000", "Quantity not specified", 240, 4), P(nil, "undetermined", "10043", "1 cup, cooked", 240, 1)]),
        ("Yogurt, Greek, nonfat milk, plain", 59.0, [P(nil, "undetermined", "60598", "1 container, NFS", 150, 3), P(nil, "undetermined", "64562", "1 5.3 oz container", 150, 1), P(nil, "undetermined", "90000", "Quantity not specified", 150, 5), P(nil, "undetermined", "60039", "1 6 oz container", 170, 2), P(nil, "undetermined", "10205", "1 cup", 245, 4)]),
        ("Nectarines, raw", 39.0, [P(1.0, "each", "2-1/3\" dia", nil, 129.0, 2), P(1.0, "each", "2-3/4\" dia", nil, 156.0, 4), P(1.0, "each", " 2-1/2\" dia", nil, 142.0, 3), P(1.0, "serving", "NLEA", nil, 140.0, 5), P(1.0, "cup", " slices", nil, 143.0, 1), P(1.0, "RACC", nil, nil, 140.0, 1)]),
        ("Eggs, Grade A, Large, egg whole", 148, [P(1.0, "egg", "whole without shell", nil, 50.3, 1), P(1.0, "RACC", nil, nil, 50.0, 1)]),
        ("Cheese, parmesan, grated", 421, [P(1.0, "tablespoon", nil, nil, 7.6, 1), P(1.0, "RACC", nil, nil, 5.0, 1)]),
    ]
}

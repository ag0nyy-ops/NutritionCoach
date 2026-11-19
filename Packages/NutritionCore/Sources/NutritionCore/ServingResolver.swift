import Foundation

/// One way of measuring a food: "3 oz (84 g)", "11 pieces (85 g)", "1 sandwich". Nutrition math stays per gram;
/// `grams` is the weight of the whole serving (all `quantity` units), always supplied by the source, never derived from a volume.
public struct Serving: Codable, Hashable, Sendable {
    public var label: String
    public var grams: Double
    /// Singular unit: "oz", "piece", "sandwich", "cup", "serving", "g".
    public var unit: String
    public var quantity: Double
    public init(label: String, grams: Double, unit: String, quantity: Double) {
        self.label = label; self.grams = grams; self.unit = unit; self.quantity = quantity
    }

    /// The last resort, shown explicitly as "per 100 g".
    public static let per100g = Serving(label: "per 100 g", grams: 100, unit: "g", quantity: 100)
    public var isPer100g: Bool { self == .per100g }

    /// A menu item with no published weight ("1 sandwich"): the nutrition is per item, carried on a nominal 100 g so the per-gram math still holds.
    public static func weightless(_ label: String) -> Serving {
        let h = HouseholdMeasure.parse(label)
        return Serving(label: label, grams: 100, unit: h?.unit ?? "serving", quantity: h?.quantity ?? 1)
    }
    public var isWeightless: Bool { grams == 100 && !isPer100g && unit != "g" && unit != "oz" && !label.contains("(") }

    /// A stored serving (a food's `servingLabel` + `servingGrams`) read back: the unit and quantity come from the label.
    /// The old "100 g" placeholder with 100 g is the per-100 g fallback.
    public init(label: String, grams: Double) {
        let l = label.trimmingCharacters(in: .whitespaces)
        if grams == 100, l == "100 g" || l == Self.per100g.label || l.isEmpty { self = .per100g; return }
        let h = HouseholdMeasure.parse(l)
        self.init(label: l.isEmpty ? "\(Self.number(grams)) g" : l, grams: grams, unit: h?.unit ?? "serving", quantity: h?.quantity ?? 1)
    }

    /// `amount` servings in words: 2 x "5 crackers (14.9 g)" is "10 crackers", 0.5 x "1 cup (158 g)" is "1/2 cup", 2 x "1 bar" is "2 bars".
    public func amountText(_ amount: Double) -> String {
        let q = amount * quantity
        if unit == "g" || unit == "ml" { return "\(Self.number(q)) \(unit)" }
        return "\(Self.fraction(q)) \(Self.plural(unit, q))"
    }

    /// Builds the label from the parts: "3 oz (84 g)", "11 pieces (85 g)", "1/4 cup (30 g)", "240 ml", "28 g".
    /// `basis` is "g", or "ml" for drinks whose source lists nutrition per 100 ml.
    public init(quantity: Double, unit: String, grams: Double, basis: String = "g") {
        let n = Self.number(grams)
        let label: String
        if unit == "g" || unit == "ml" { label = "\(n) \(unit)" }
        else { label = "\(Self.fraction(quantity)) \(Self.plural(unit, quantity)) (\(n) \(basis))" }
        self.init(label: label, grams: grams, unit: unit, quantity: quantity)
    }

    static func number(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r >= 20 || r == r.rounded() ? String(Int(r.rounded())) : String(r)
    }

    /// 0.25 -> "1/4", 2.5 -> "2 1/2", 0.33 -> "1/3", 17 -> "17", 1.6 -> "1.6".
    public static func fraction(_ q: Double) -> String {
        let whole = q.rounded(.down), rest = q - whole
        let names: [(Double, String)] = [(0.125, "1/8"), (0.25, "1/4"), (1.0 / 3, "1/3"), (0.5, "1/2"), (2.0 / 3, "2/3"), (0.75, "3/4")]
        if rest < 0.005 { return String(Int(whole)) }
        if let f = names.first(where: { abs($0.0 - rest) < 0.011 }) { return whole == 0 ? f.1 : "\(Int(whole)) \(f.1)" }
        return String((q * 100).rounded() / 100)
    }

    private static let invariant: Set<String> = ["oz", "fl oz", "tbsp", "tsp", "g", "ml", "lb", "medium", "large", "small", "extra large", "jumbo", "whole"]
    static func plural(_ unit: String, _ q: Double) -> String {
        guard q > 1.005, !invariant.contains(unit), !unit.hasSuffix("s") || unit.hasSuffix("ss") else { return unit }
        if unit.hasSuffix("ch") || unit.hasSuffix("sh") || unit.hasSuffix("x") || unit.hasSuffix("ss") { return unit + "es" }
        if unit.hasSuffix("y"), let b = unit.dropLast().last, !"aeiou".contains(b) { return unit.dropLast() + "ies" }
        if unit.hasSuffix("f"), unit.hasSuffix("loaf") || unit.hasSuffix("leaf") || unit.hasSuffix("half") { return unit.dropLast() + "ves" }
        return unit + "s"
    }
}

/// A household measure as a label prints it: "about 17 crisps", "1-3/4 Cups", "2 Tbsp (32g)", "1 ONZ", "bar (1.5 oz)".
public struct HouseholdMeasure: Equatable, Sendable {
    public var quantity: Double
    /// Normalised singular unit ("oz", "fl oz", "cup", "tbsp", "tsp", "piece", "slice", "g", "ml", or the label's own noun).
    public var unit: String
    /// Weight the text itself states: a parenthetical "(152g)" / "(1.5 oz)", or the measure when it is a mass.
    public var grams: Double?
    /// Volume the text itself states ("(240 ml)", "8 fl oz"). Never turned into grams here.
    public var milliliters: Double?
    public var approximate = false
    /// Preparation or size detail after the unit: "diced", "3-1/2\" dia".
    public var note = ""

    public static let massGrams: [String: Double] = ["g": 1, "oz": Mass.gramsPerOunce, "lb": Mass.gramsPerPound, "kg": 1000, "mg": 0.001]
    public static let volumeMl: [String: Double] = ["ml": 1, "l": 1000, "fl oz": 29.5735, "cup": 240, "tbsp": 15, "tsp": 5]

    private static let unitAliases: [String: String] = {
        var m: [String: String] = [:]
        for (unit, names) in [
            ("oz", ["oz", "onz", "ounce", "ounces", "oz."]), ("fl oz", ["fl oz", "floz", "fl. oz", "fl. oz.", "fl oz.", "fluid ounce", "fluid ounces", "fl ounce", "fl ounces", "fz", "flz"]),
            ("cup", ["cup", "cups", "c", "c.", "cu"]), ("tbsp", ["tbsp", "tbsp.", "tablespoon", "tablespoons", "tbs", "tbs.", "tbl", "tbls", "tbsps"]),
            ("tsp", ["tsp", "tsp.", "teaspoon", "teaspoons", "tsps"]), ("g", ["g", "g.", "gram", "grams", "grm", "gm", "gr"]),
            ("ml", ["ml", "ml.", "milliliter", "milliliters", "millilitre", "millilitres", "mlt", "cc"]), ("l", ["l", "liter", "liters", "litre", "litres"]),
            ("lb", ["lb", "lbs", "lb.", "pound", "pounds"]), ("kg", ["kg", "kilogram", "kilograms"]), ("mg", ["mg"]),
            ("piece", ["piece", "pieces", "pc", "pcs", "pc.", "pcs.", "pce"]), ("slice", ["slice", "slices", "slc"]),
            ("serving", ["serving", "servings", "portion", "portions", "srv", "racc", "nlea serving", "serving nlea", "quantity not specified"]),
            ("whole", ["each", "ea", "whole"]), ("stick", ["stick", "sticks", "stic"]),
        ] { for n in names { m[n] = unit } }
        return m
    }()
    private static let numberWords: [String: Double] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                                                        "ten": 10, "twelve": 12, "half": 0.5, "a": 1, "an": 1]
    private static let glyphs: [Character: String] = ["½": " 1/2", "¼": " 1/4", "¾": " 3/4", "⅓": " 1/3", "⅔": " 2/3", "⅛": " 1/8"]

    private static func num(_ s: Substring) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    /// A leading "12 g" / "1.5 oz" / "240ml" style amount anywhere in `s`.
    private static func stated(_ s: String) -> (grams: Double?, ml: Double?) {
        var grams: Double?, ml: Double?
        let pattern = /(\d+(?:[.,]\d+)?)\s*(fl\.?\s*oz|fluid ounces?|grams?|grm|ounces?|onz|oz|ml|mlt|kg|lbs?|g)\b/
        for m in s.matches(of: pattern) {
            guard let v = num(m.1), v > 0 else { continue }
            let u = unitAliases[String(m.2).replacingOccurrences(of: ".", with: "")] ?? (m.2.hasPrefix("fl") ? "fl oz" : String(m.2))
            if grams == nil, let k = massGrams[u] { grams = v * k }
            if ml == nil, let k = volumeMl[u] { ml = v * k }
        }
        return (grams, ml)
    }

    public static func parse(_ text: String) -> HouseholdMeasure? {
        var s = String(text.lowercased().flatMap { glyphs[$0].map(Array.init) ?? [$0] })
        var approx = false
        // "2.25 cups | about", "about 17 crisps", "approx. 3 pieces", "~12 chips"
        for word in ["| about", "|about", "approximately", "approx.", "approx", "about", "abt.", "abt", "~", "≈", "makes"] where s.contains(word) {
            s = s.replacingOccurrences(of: word, with: " "); approx = true
        }
        s = s.replacingOccurrences(of: ";", with: ",")
        // a second item after "&" ("1 biscuit (55g) & 1/4 tsp herb blend (0.6g)") is not part of the measure
        if let cut = s.firstRange(of: /\s[&+]\s/) { s = String(s[..<cut.lowerBound]) }
        // parentheticals: a stated weight/volume, or a note
        var grams: Double?, ml: Double?, note = ""
        for m in s.matches(of: /[\(\[]([^\)\]]*)[\)\]]?/).reversed() {
            let inner = String(m.1), st = stated(inner)
            if st.grams != nil || st.ml != nil { grams = grams ?? st.grams; ml = ml ?? st.ml } else if !inner.isEmpty { note = inner.trimmingCharacters(in: .whitespaces) }
            s.removeSubrange(m.range)
        }
        s = s.replacingOccurrences(of: "|", with: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".,:-/")))
        guard !s.isEmpty || grams != nil || ml != nil else { return nil }

        // quantity: mixed "1-3/4" / "2 1/2", fraction "1/4", range "2-3" (midpoint), decimal, word
        var qty: Double?
        var rest = Substring(s)
        if let m = rest.prefixMatch(of: /(\d+)\s*[-\s]\s*(\d+)\s*\/\s*(\d+)/), let w = Double(m.1), let n = Double(m.2), let d = Double(m.3), d > 0, n < d {
            qty = w + n / d; rest = rest[m.range.upperBound...]
        } else if let m = rest.prefixMatch(of: /(\d+)\s*\/\s*(\d+)/), let n = Double(m.1), let d = Double(m.2), d > 0 {
            qty = n / d; rest = rest[m.range.upperBound...]
        } else if let m = rest.prefixMatch(of: /(\d+(?:[.,]\d+)?)\s*(?:-|–|to)\s*(\d+(?:[.,]\d+)?)(?![\d\/])/), let a = num(m.1), let b = num(m.2), b > a {
            qty = (a + b) / 2; approx = true; rest = rest[m.range.upperBound...]
        } else if let m = rest.prefixMatch(of: /\d+(?:[.,]\d+)?|[.,]\d+/), let v = num(m.0) ?? Double("0" + m.0.replacingOccurrences(of: ",", with: ".")) {
            qty = v; rest = rest[m.range.upperBound...]
        } else if let m = rest.prefixMatch(of: /([a-z]+)\b/), let v = numberWords[String(m.1)], rest.count > m.0.count {
            qty = v; rest = rest[m.range.upperBound...]
        }
        var unitText = String(rest.trimmingCharacters(in: .whitespaces).drop { "-x× ".contains($0) })       // "2 x 30 g"; only in front, or "1 box" loses its x
        if unitText.hasPrefix("of ") { unitText.removeFirst(3) }
        if let m = unitText.prefixMatch(of: /serving\s+(?:\d+\s+)?(?=[a-z])/) { unitText.removeSubrange(m.range) }      // SR Legacy "serving packet", "serving 1 cube"
        // a weight glued on after the unit: "bar 1.4 oz", "slice 28 g", "tbsp 32g"
        if let m = unitText.firstMatch(of: /[\s,\/]+\d+(?:[.,]\d+)?\s*(?:g|grams?|oz|ml)\b.*$/) {
            let st = stated(String(unitText[m.range])); grams = grams ?? st.grams; ml = ml ?? st.ml
            unitText.removeSubrange(m.range)
        }
        // "cup, diced" / "cup diced"
        if let comma = unitText.firstIndex(of: ",") {
            let tail = unitText[unitText.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty, tail != "nfs", !tail.hasPrefix("ns as to") { note = note.isEmpty ? tail : "\(tail), \(note)" }
            unitText = String(unitText[..<comma])
        }
        unitText = unitText.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".,:/")))
        var unit: String
        if let known = unitAliases[unitText] { unit = known }
        else if let first = unitText.split(separator: " ").first, let known = unitAliases[String(first)], ["oz", "cup", "tbsp", "tsp", "g", "ml", "lb", "slice", "piece"].contains(known) {
            // "cup shredded", "oz dry", "slice thin"
            unit = known
            let tail = unitText.dropFirst(first.count).trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { note = note.isEmpty ? tail : "\(tail), \(note)" }
        } else if unitText.hasPrefix("fl") , let known = unitAliases[unitText.replacingOccurrences(of: ".", with: "")] { unit = known }
        else { unit = singular(unitText) }
        if unit.isEmpty {
            // the whole text was a weight or volume: "30 g" inside parentheses only, or nothing but a number
            if let g = grams { return HouseholdMeasure(quantity: g, unit: "g", grams: g, milliliters: ml, approximate: approx, note: note) }
            if let v = ml { return HouseholdMeasure(quantity: v, unit: "ml", grams: nil, milliliters: v, approximate: approx, note: note) }
            return nil
        }
        let q = qty ?? 1
        guard q > 0 else { return nil }
        if let k = massGrams[unit] { grams = unit == "oz" || unit == "lb" ? grams ?? q * k : q * k }   // "55 g (2 oz)" is 55 g; "3 oz (85g)" is 85 g
        if ["ml", "l", "fl oz"].contains(unit), let k = volumeMl[unit] { ml = ml ?? q * k }   // cups and spoons are not a stated volume
        if unit == "kg" || unit == "mg", let g = grams { return HouseholdMeasure(quantity: g, unit: "g", grams: g, milliliters: ml, approximate: approx, note: note) }
        if unit == "l", let v = ml { return HouseholdMeasure(quantity: v, unit: "ml", grams: grams, milliliters: v, approximate: approx, note: note) }
        return HouseholdMeasure(quantity: q, unit: unit, grams: grams, milliliters: ml, approximate: approx, note: note)
    }

    /// "crisps" -> "crisp", "cookies" -> "cookie", "sandwiches" -> "sandwich"; multi-word units keep their words ("grilled link").
    static func singular(_ s: String) -> String {
        if s.hasSuffix("'s") || s.hasSuffix("\u{2019}s") { return s }                     // "McDonald's" is a name, not a plural: it was cut to "mcdonald'"
        var words = s.split(separator: " ").map(String.init)
        if words.count > 1 { words[0] = singular(words[0]) }
        guard var w = words.last else { return "" }
        if w.count > 3, w.hasSuffix("ies"), !w.hasSuffix("kies") { w = w.dropLast(3) + "y" }
        else if w.count > 4, w.hasSuffix("ches") || w.hasSuffix("shes") || w.hasSuffix("xes") || w.hasSuffix("sses") { w = String(w.dropLast(2)) }
        else if w.count > 4, w.hasSuffix("ves"), w.hasSuffix("loaves") || w.hasSuffix("leaves") || w.hasSuffix("halves") { w = w.dropLast(3) + "f" }
        else if w.count > 2, w.hasSuffix("s"), !w.hasSuffix("ss"), !w.hasSuffix("us") { w = String(w.dropLast()) }
        words[words.count - 1] = w
        return words.joined(separator: " ")
    }
}

/// A portion row from USDA (`foodPortions[]` in Foundation / SR Legacy / FNDDS, `foodMeasures[]` in search results).
public struct FoodPortionInfo: Codable, Hashable, Sendable {
    public var amount: Double?
    /// `measureUnit.name` ("cup", "RACC", "undetermined").
    public var unit: String?
    public var modifier: String?
    /// FNDDS `portionDescription` / search `disseminationText` ("1 cup, diced", "Quantity not specified").
    public var text: String?
    public var gramWeight: Double
    public var rank: Int
    public init(amount: Double? = nil, unit: String? = nil, modifier: String? = nil, text: String? = nil, gramWeight: Double, rank: Int = 0) {
        self.amount = amount; self.unit = unit; self.modifier = modifier; self.text = text; self.gramWeight = gramWeight; self.rank = rank
    }
}

/// What a source says about a food's servings, in the source's own terms.
public struct ServingFacts: Sendable, Equatable {
    /// USDA Branded `servingSize` / Open Food Facts `serving_quantity`.
    public var labelSize: Double?
    /// USDA Branded `servingSizeUnit` ("g", "GRM", "ml", "MLT", "MG").
    public var labelUnit: String?
    /// USDA Branded `householdServingFullText` / Open Food Facts `serving_size` / a custom food's description.
    public var household: String?
    public var portions: [FoodPortionInfo]
    /// kcal per 100 g, when known: keeps a 1,900 kcal "1 cup" of oil from being the default.
    public var kcalPer100g: Double?

    public init(labelSize: Double? = nil, labelUnit: String? = nil, household: String? = nil, portions: [FoodPortionInfo] = [], kcalPer100g: Double? = nil) {
        self.labelSize = labelSize; self.labelUnit = labelUnit; self.household = household; self.portions = portions; self.kcalPer100g = kcalPer100g
    }
    public static func usdaBranded(servingSize: Double?, servingSizeUnit: String?, householdServingFullText: String?, kcalPer100g: Double? = nil) -> ServingFacts {
        ServingFacts(labelSize: servingSize, labelUnit: servingSizeUnit, household: householdServingFullText, kcalPer100g: kcalPer100g)
    }
    public static func usdaPortions(_ portions: [FoodPortionInfo], kcalPer100g: Double? = nil) -> ServingFacts { ServingFacts(portions: portions, kcalPer100g: kcalPer100g) }
    public static func openFoodFacts(servingSize: String?, servingQuantity: Double?) -> ServingFacts {
        ServingFacts(labelSize: servingQuantity, labelUnit: nil, household: servingSize)
    }
    public static func custom(grams: Double?, label: String?) -> ServingFacts { ServingFacts(labelSize: grams, labelUnit: "g", household: label) }
}

public struct ResolvedServing: Sendable, Equatable {
    public var serving: Serving
    /// Other ways to measure the same food, best first. Never includes `serving` or the 100 g fallback.
    public var alternates: [Serving]
}

/// Picks the default serving for a food from any source:
/// the user's last-used serving -> the labeled serving -> the best household portion (serving / medium / piece / slice first)
/// -> count-based portions -> plain measures (oz, cup, tbsp) -> "per 100 g" as the last resort.
public enum ServingResolver {
    public static func resolve(_ facts: ServingFacts, lastUsed: Serving? = nil) -> ResolvedServing {
        var ranked: [Serving] = []
        if let s = labeled(facts) { ranked.append(s) }
        // FNDDS marks its own default with a "Quantity not specified" row: a portion of that same weight is the one USDA means
        // ("1 Big Mac (205 g)", not "1 Mac Jr (135 g)"; "1 steak", not "1 slice, any size (30 g)")
        let nominal = facts.portions.first { ($0.text ?? "").lowercased().contains("quantity not specified") }?.gramWeight
        ranked += facts.portions
            .compactMap { p in serving(p).map { (s: $0.0, score: score($0.1, grams: p.gramWeight, kcalPer100g: facts.kcalPer100g) + (nominal.map { abs($0 - p.gramWeight) < 0.5 } == true ? 3 : 0), rank: p.rank) } }
            .sorted { ($0.score, -$0.rank) > ($1.score, -$1.rank) }.map(\.s)
        if let lastUsed, lastUsed.grams > 0 { ranked.insert(lastUsed, at: 0) }
        var seen = Set<String>()
        ranked = ranked.filter { seen.insert($0.label).inserted }
        guard let first = ranked.first else { return ResolvedServing(serving: .per100g, alternates: []) }
        return ResolvedServing(serving: first, alternates: Array(ranked.dropFirst().prefix(8)))
    }

    // MARK: the labeled serving (USDA Branded, Open Food Facts, custom foods)

    static func labeled(_ f: ServingFacts) -> Serving? {
        let h = f.household.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : HouseholdMeasure.parse($0) }
        var size = f.labelSize.flatMap { $0 > 0 ? $0 : nil }
        var basis = "g"
        switch f.labelUnit?.lowercased() {
        case "ml", "mlt": basis = "ml"
        case "mg": size = size.map { $0 >= 500 ? $0 / 1000 : $0 }                  // "28000 MG" is 28 g; "198 MG" on a tray is a mislabelled 198 g
        case "oz", "onz": size = size.map { $0 * Mass.gramsPerOunce }
        case "kg": size = size.map { $0 * 1000 }
        default: break
        }
        // no explicit size: only a weight, or a volume in ml, that the text itself states (drinks list nutrition per 100 ml)
        if size == nil, let h {
            if let g = h.grams { size = g } else if let v = h.milliliters { size = v; basis = "ml" }
        }
        guard let size, size >= 0.5 else { return nil }
        if f.labelUnit == nil, let h, h.grams == nil, h.milliliters != nil { basis = "ml" }            // OFF drinks: serving_quantity is ml
        guard var h else { return Serving(quantity: size, unit: basis, grams: size) }
        if h.unit == "g" || h.unit == "ml" {
            // "30 g (3 biscuits)": the count is in the note
            guard let n = HouseholdMeasure.parse(h.note), HouseholdMeasure.massGrams[n.unit] == nil, n.unit != "ml" else { return Serving(quantity: size, unit: basis, grams: size) }
            h = n
        }
        return Serving(quantity: h.quantity, unit: h.unit, grams: size, basis: basis)
    }

    // MARK: USDA portions

    /// A portion as a serving plus the parsed measure used to score it. Skips rows with no weight and bare "1 g" / "100 g" rows.
    static func serving(_ p: FoodPortionInfo) -> (Serving, HouseholdMeasure)? {
        guard p.gramWeight > 0 else { return nil }
        let unit = p.unit.flatMap { ["undetermined", ""].contains($0.lowercased()) ? nil : $0 }
        let modifier = p.modifier.flatMap { $0.allSatisfy(\.isNumber) ? nil : $0.trimmingCharacters(in: .whitespaces) } ?? ""      // FNDDS modifiers are numeric codes
        var text: String
        let amount = p.amount.flatMap { $0 > 0 ? $0 : nil } ?? 1                                         // a few SR Legacy rows say 0.0 cup
        if let t = p.text, !t.isEmpty { text = t }                                                       // FNDDS: "1 cup, diced"
        else if let unit { text = "\(amount) \(unit)" + (modifier.isEmpty ? "" : ", \(modifier)") } // Foundation: cup + "slices"
        else { text = "\(amount) \(modifier)" }                                                   // SR Legacy: 3 + "oz", 1 + "slice (1 oz)"
        if text.lowercased().contains("quantity not specified") { text = "1 serving" }
        guard var h = HouseholdMeasure.parse(text), h.unit != "g", h.unit != "ml" else { return nil }
        // SR Legacy says "1 large", "1 medium (7\" long)": the size is the unit
        h.grams = p.gramWeight
        var s = Serving(quantity: h.quantity, unit: h.unit, grams: p.gramWeight)
        if !h.note.isEmpty, !h.note.contains(where: \.isNumber), h.note.count <= 24, h.unit != "serving" {   // keep "diced", drop dimensions and counts
            s.label = "\(Serving.fraction(h.quantity)) \(Serving.plural(h.unit, h.quantity)), \(h.note) (\(Serving.number(p.gramWeight)) g)"
        }
        return (s, h)
    }

    private static let prepNotes = ["crushed", "diced", "mashed", "chopped", "shredded", "sliced", "slices", "grated", "pureed", "melted", "packed", "whipped",
                                    "crumbled", "ground", "cubes", "cubed", "halves", "pieces", "sections", "quartered", "dry", "yields", "thin", "thick", "crumbs", "not eaten"]
    private static let bulk = ["lb", "quart", "gallon", "pint", "l", "package", "pkg", "bunch", "head", "loaf", "roast", "unit", "jar", "pie", "cake", "tub", "recipe", "batch",
                               "bird", "rack", "stick"]
    /// Fine as a default when they hold one portion (a yogurt cup, a can of soda), bulk otherwise.
    private static let containers = ["container", "can", "bottle", "bag", "box", "carton", "pouch", "packet", "pack", "tray", "bowl", "cup"]
    private static let awkward = ["leaf", "sprig", "cubic inch", "inch cube", "dash", "pinch", "drop", "shot", "strip", "ring", "stalk", "floweret", "spear tip"]
    private static let sizes: [String: Double] = ["medium": 100, "regular": 96, "large": 85, "small": 80, "extra large": 75, "jumbo": 72, "extra small": 70, "mini": 70]

    /// Higher is a better default. Tiers: serving/medium/piece/slice (about 100), one named item (95), sizes, counts (72), oz (70), cup, tbsp, fl oz, tsp, bulk.
    static func score(_ h: HouseholdMeasure, grams: Double, kcalPer100g: Double?) -> Double {
        let words = h.unit.split(separator: " ").map(String.init)
        var s: Double
        switch h.unit {
        case "serving": s = 98
        case "piece", "slice": s = 100
        case "oz": s = 70
        case "cup": s = 60
        case "tbsp": s = 58
        case "fl oz": s = 55
        case "tsp": s = 50
        case _ where sizes[h.unit] != nil: s = sizes[h.unit]!
        case _ where awkward.contains { h.unit.contains($0) }: s = 30
        case "whole": s = grams <= 400 ? 97 : 10
        case _ where words.contains { bulk.contains($0) }: s = 10
        case _ where words.contains { containers.contains($0) }: s = grams <= 400 ? 90 : 10
        case _ where h.quantity > 1.005: s = 72                                                   // "5 crackers"
        default:                                                                                  // one named item: "1 egg", "1 medium bagel"
            s = words.compactMap { sizes[$0] }.first ?? 99
            if grams < 12 { s -= 30 }                                                             // one 3 g cracker is not a serving
        }
        if h.unit != "piece", h.unit != "slice", h.unit != "serving", h.quantity < 0.999, s >= 90 { s -= 3 }                // "1/2 breast" after "1 breast"
        if prepNotes.contains(where: { h.note.contains($0) }) { s -= 8 }
        if grams > 600 || grams < 2 { s -= 30 }
        if let k = kcalPer100g, grams * k / 100 > 600 { s -= 25 }
        return s
    }

    // MARK: quantity-prefixed queries

    /// Applies "2 eggs" / "6 oz chicken breast" / "1.5 cups milk" to a resolved serving.
    /// Mass units are exact. Volume units are used only when the food has a volume portion with grams from its source.
    /// A bare count multiplies the matching serving ("slice", "egg") or else the default one.
    public static func apply(_ q: QuantityQuery, to resolved: ResolvedServing) -> AppliedQuantity? {
        let all = [resolved.serving] + resolved.alternates
        guard let unit = q.unit else {
            // "2 eggs": a serving named after a word in the query wins ("1 egg"), else the default serving
            let words = Set(FoodText.words(q.query))
            let named = all.first { s in !HouseholdMeasure.massGrams.keys.contains(s.unit) && !HouseholdMeasure.volumeMl.keys.contains(s.unit) && FoodText.words(s.unit).contains(where: words.contains) }
            let s = named ?? resolved.serving
            if s.isPer100g { return nil }
            let countLike = HouseholdMeasure.massGrams[s.unit] == nil && HouseholdMeasure.volumeMl[s.unit] == nil
            return AppliedQuantity(serving: s, unit: .servings, amount: countLike ? q.quantity / max(s.quantity, 0.01) : q.quantity)
        }
        switch unit {
        case .gram: return AppliedQuantity(serving: resolved.serving, unit: .grams, amount: q.quantity)
        case .ounce: return AppliedQuantity(serving: resolved.serving, unit: .ounces, amount: q.quantity)
        case .pound: return AppliedQuantity(serving: resolved.serving, unit: .ounces, amount: q.quantity * 16)
        case .cup, .tablespoon, .teaspoon, .milliliter, .fluidOunce:
            guard let ml = unit.millilitersPerUnit,
                  let s = all.first(where: { $0.unit == unit.servingUnit }) ?? all.first(where: { HouseholdMeasure.volumeMl[$0.unit] != nil }),
                  let per = HouseholdMeasure.volumeMl[s.unit] else { return nil }
            return AppliedQuantity(serving: s, unit: .servings, amount: q.quantity * ml / (s.quantity * per))
        case .slice, .piece, .serving:
            let name = unit.servingUnit
            let s = all.first { $0.unit == name } ?? resolved.serving
            if s.isPer100g { return nil }
            return AppliedQuantity(serving: s, unit: .servings, amount: s.unit == name ? q.quantity / max(s.quantity, 0.01) : q.quantity)
        }
    }
}

public struct AppliedQuantity: Sendable, Equatable {
    /// The serving the amount counts (may be an alternate: "slice" for "2 slices bread").
    public var serving: Serving
    public var unit: PortionUnit
    public var amount: Double
    public var grams: Double { Portion(unit, amount).grams(servingGrams: serving.grams) }
}

extension DescribedUnit {
    var servingUnit: String {
        switch self {
        case .gram: "g"; case .ounce: "oz"; case .pound: "lb"; case .cup: "cup"; case .tablespoon: "tbsp"; case .teaspoon: "tsp"
        case .milliliter: "ml"; case .fluidOunce: "fl oz"; case .slice: "slice"; case .piece: "piece"; case .serving: "serving"
        }
    }
}

/// "2 eggs", "6 oz chicken breast", "half cup oats": a quantity in front of a food search.
public struct QuantityQuery: Sendable, Equatable {
    public var quantity: Double
    public var unit: DescribedUnit?
    /// What to search for: "eggs", "chicken breast".
    public var query: String

    /// Numbers that belong to the food's name, not to an amount: "7 up", "5 hour energy", "3 musketeers", "2% milk", "12 grain bread".
    private static var nameNumbers: Regex<Substring> { /^(?:\d+|one|two|three|four|five|six|seven|nine|ten|twelve|half)\s*(?:%|percent|up\b|hour|musketeer|grand\b|guys\b|good\b|alive\b|lives\b|grain|bean|cheese|layer|spice|calorie|second|minute|bar\b|and\b|&|n\b|in\b|ingredient|seed|pepper|berry|meat|star|th\b|st\b|nd\b|rd\b)/ }

    /// nil when the text has no leading amount (or the number is part of the name).
    public static func parse(_ text: String) -> QuantityQuery? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard let first = t.split(separator: " ").first, t.contains(" ") || first.contains(where: \.isLetter) else { return nil }
        let startsNumeric = first.first.map { $0.isNumber || "½¼¾".contains($0) } ?? false
        let wordNumbers: Set<Substring> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "half", "quarter", "couple", "dozen"]
        guard startsNumeric || wordNumbers.contains(first), t.prefixMatch(of: nameNumbers) == nil else { return nil }
        // "half" and "quarter" are amounts only in front of a measure ("half cup oats"), not in a name ("quarter pounder", "half moon cookie")
        if first == "half" || first == "quarter", t.prefixMatch(of: /(?:half|quarter)\s+(?:a|an|of|cup|cups|c|lb|lbs|pound|pounds|tsp|tbsp|teaspoon|tablespoon|gallon|pint|dozen|oz|ounce)\b/) == nil { return nil }
        if first.allSatisfy({ $0.isNumber }), first.count >= 6 { return nil }                           // a barcode, not an amount
        let items = DescribeParser.parse(t)
        guard items.count == 1, let item = items.first, item.quantity > 0, item.quantity <= 5000, item.query.contains(where: \.isLetter) else { return nil }
        return QuantityQuery(quantity: item.quantity, unit: item.unit, query: item.query)
    }
}

public extension Portion {
    /// The same weight of food counted in another serving or unit, on the stepper's grid (servings in quarters, grams whole, ounces in tenths).
    static func snapped(grams: Double, to unit: PortionUnit, servingGrams: Double) -> Double {
        let v = convert(grams: grams, to: unit, servingGrams: servingGrams)
        switch unit {
        case .grams: return v.rounded()
        case .ounces: return (v * 10).rounded() / 10
        case .servings: return max(0.25, (v * 4).rounded() / 4)
        }
    }
    /// The stepper's step: servings move in quarters up to 1 and halves above it.
    static func step(_ unit: PortionUnit, amount: Double, up: Bool) -> Double {
        switch unit {
        case .grams: 10
        case .ounces: 0.5
        case .servings: (up ? amount < 1 : amount <= 1) ? 0.25 : 0.5
        }
    }
}

import Foundation

public enum DescribedUnit: String, Sendable, Equatable {
    case gram, ounce, pound, cup, tablespoon, teaspoon, milliliter, fluidOunce
    case slice, piece, serving

    public var isMass: Bool { self == .gram || self == .ounce || self == .pound }
    public var isVolume: Bool { [.cup, .tablespoon, .teaspoon, .milliliter, .fluidOunce].contains(self) }
    /// Exact for mass units; nil otherwise.
    public var gramsPerUnit: Double? {
        switch self { case .gram: 1; case .ounce: Mass.gramsPerOunce; case .pound: Mass.gramsPerPound; default: nil }
    }
    /// Milliliters per unit for volume units (grams need the food's density, so callers treat that as an estimate).
    public var millilitersPerUnit: Double? {
        switch self { case .cup: 240; case .tablespoon: 15; case .teaspoon: 5; case .milliliter: 1; case .fluidOunce: 29.5735; default: nil }
    }
}

/// One food from a sentence like "2 chicken breasts and a cup of jasmine rice".
public struct ParsedFoodItem: Sendable, Equatable {
    public var query: String               // what to search for, e.g. "chicken breast"
    public var quantity: Double            // 2, 1, 0.5 ...
    public var unit: DescribedUnit?        // nil = a count of the food itself ("2 chicken breasts")
    public var size: PortionSize?          // "medium fries", "large egg"
    public var brand: String               // a restaurant or brand named with the food ("mcdonalds"), "" when none
    public init(query: String, quantity: Double, unit: DescribedUnit? = nil, size: PortionSize? = nil, brand: String = "") {
        self.query = query; self.quantity = quantity; self.unit = unit; self.size = size; self.brand = brand
    }
}

/// A size word said with a food. It picks the portion of that size the database lists ("1 medium" fries = 145 g), never a number of its own.
public enum PortionSize: String, Sendable, Codable, CaseIterable {
    case kids, small, medium, large, extraLarge
    /// The words for it, as people say them and as databases label portions.
    public var words: [String] {
        switch self {
        case .kids: ["kids", "kid", "child", "childs", "children", "junior", "jr", "happy meal"]
        case .small: ["small", "sm", "snack size", "snack"]
        case .medium: ["medium", "med", "regular", "reg"]
        case .large: ["large", "lg", "big"]
        case .extraLarge: ["extra large", "xl", "jumbo", "super size", "supersize"]
        }
    }
    /// The size a phrase names, matching whole words ("medium fries" → medium; "mediterranean" → nil).
    public static func named(in text: String) -> PortionSize? {
        let padded = " " + FoodText.normalize(text) + " "
        for size in [PortionSize.extraLarge, .kids, .small, .medium, .large] where size.words.contains(where: { padded.contains(" \($0) ") }) { return size }
        return nil
    }
    /// The phrase with this size's words taken out.
    public func removed(from text: String) -> String {
        var padded = " " + text.lowercased() + " "
        for w in words.sorted(by: { $0.count > $1.count }) { padded = padded.replacingOccurrences(of: " \(w) ", with: " ") }
        return padded.split(separator: " ").joined(separator: " ")
    }
}

/// Rule-based fallback for describe-your-food, used when on-device Foundation Models isn't available.
public enum DescribeParser {
    private static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "half": 0.5, "quarter": 0.25, "couple": 2, "few": 3, "dozen": 12,
    ]
    private static let units: [(DescribedUnit, [String])] = [
        (.gram, ["g", "gram", "grams", "gm", "gms"]), (.ounce, ["oz", "ounce", "ounces"]), (.pound, ["lb", "lbs", "pound", "pounds"]),
        (.cup, ["cup", "cups", "c"]), (.tablespoon, ["tbsp", "tablespoon", "tablespoons", "tbs"]), (.teaspoon, ["tsp", "teaspoon", "teaspoons"]),
        (.milliliter, ["ml", "milliliter", "milliliters"]), (.fluidOunce, ["floz", "fl"]),
        (.slice, ["slice", "slices"]), (.piece, ["piece", "pieces", "scoop", "scoops", "bar", "bars", "bottle", "bottles", "can", "cans"]),
        (.serving, ["serving", "servings"]),
    ]
    /// "and" is part of these dish names, not a separator.
    private static let compounds = ["mac and cheese", "salt and pepper", "peanut butter and jelly", "fish and chips", "rice and beans",
                                    "bread and butter", "oil and vinegar", "sweet and sour", "half and half", "surf and turf"]
    private static let filler = ["i had", "i ate", "i have", "i drank", "for breakfast", "for lunch", "for dinner", "for a snack", "ate", "had",
                                 "some", "about", "around", "approximately", "roughly", "of course"]

    public static func parse(_ text: String) -> [ParsedFoodItem] {
        var t = " " + text.lowercased().replacingOccurrences(of: "½", with: " 1/2 ").replacingOccurrences(of: "¼", with: " 1/4 ") + " "
        for (i, c) in compounds.enumerated() { t = t.replacingOccurrences(of: c, with: "§\(i)§") }
        for sep in [" and ", " & ", " + ", " plus ", " with ", ",", ";", "\n", " then "] { t = t.replacingOccurrences(of: sep, with: "|") }
        return t.split(separator: "|").compactMap { chunk in
            var s = String(chunk)
            for (i, c) in compounds.enumerated() { s = s.replacingOccurrences(of: "§\(i)§", with: c) }
            return parseChunk(s)
        }
    }

    private static func parseChunk(_ raw: String) -> ParsedFoodItem? {
        var s = " " + raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + " "
        for f in filler { s = s.replacingOccurrences(of: " \(f) ", with: " ") }
        var tokens = s.split(separator: " ").map(String.init)
        guard !tokens.isEmpty else { return nil }

        // quantity: "2", "1.5", "1/2", "1 1/2", "200g", words
        var qty: Double?
        func number(_ tok: String) -> Double? {
            if let d = Double(tok.replacingOccurrences(of: ",", with: ".")) { return d }
            let p = tok.split(separator: "/")
            if p.count == 2, let n = Double(p[0]), let d = Double(p[1]), d != 0 { return n / d }
            return nil
        }
        var attachedUnit: DescribedUnit?
        if let m = tokens[0].range(of: #"^\d+(\.\d+)?"#, options: .regularExpression), m.upperBound != tokens[0].endIndex {
            // "200g" / "8oz"
            let numPart = String(tokens[0][m]), unitPart = String(tokens[0][m.upperBound...])
            if let u = units.first(where: { $0.1.contains(unitPart) }) { qty = Double(numPart); attachedUnit = u.0; tokens.removeFirst() }
        }
        if qty == nil, let n = number(tokens[0]) {
            qty = n; tokens.removeFirst()
            if let f = tokens.first, let frac = number(f), f.contains("/") { qty = n + frac; tokens.removeFirst() }   // "1 1/2"
        } else if qty == nil, let w = numberWords[tokens[0]] {
            qty = w; tokens.removeFirst()
            if (tokens.first == "a" || tokens.first == "an"), w < 1 { tokens.removeFirst() }                          // "half a cup"
            if w == 1, let next = tokens.first, ["couple", "few", "dozen"].contains(next) { qty = numberWords[next]; tokens.removeFirst() }  // "a couple of"
            if tokens.first == "of" { tokens.removeFirst() }                                                           // "couple of eggs"
        }

        var unit = attachedUnit
        if unit == nil, let first = tokens.first, let u = units.first(where: { $0.1.contains(first) }), tokens.count > 1 || qty != nil {
            // a unit only counts if something follows it ("1 cup rice"), except "2 slices" style needs the food after
            if tokens.count > 1 { unit = u.0; tokens.removeFirst() }
        }
        if tokens.first == "of" { tokens.removeFirst() }
        var name = tokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let size = PortionSize.named(in: name)
        if let size, !size.removed(from: name).isEmpty { name = size.removed(from: name) }   // "medium fries" → fries, medium
        guard !name.isEmpty else { return nil }
        return ParsedFoodItem(query: name, quantity: qty ?? 1, unit: unit, size: size)
    }
}

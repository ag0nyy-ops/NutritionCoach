import Foundation

/// What the food log's command bar understood from one typed line: foods to look up, an optional quick add, and an optional meal.
public struct CommandBarLine: Sendable, Equatable {
    public var items: [ParsedFoodItem]
    /// "500 kcal 30p" or "30p 40c 10f": calories and macros with no food behind them.
    public var quickAdd: Nutrition?
    /// "breakfast", "lunch", "dinner" or "snacks" when the line named one ("lunch: ...", "@dinner", "... for a snack").
    public var meal: String?
    public init(items: [ParsedFoodItem] = [], quickAdd: Nutrition? = nil, meal: String? = nil) {
        self.items = items; self.quickAdd = quickAdd; self.meal = meal
    }
    public var isEmpty: Bool { items.isEmpty && quickAdd == nil }
}

/// The command bar's grammar on top of `DescribeParser`:
/// - foods split on "and", ",", "+", "with": "2 eggs and toast"
/// - a quantity in front or behind: "chipotle bowl 1.5", "big mac x2", "2x hash brown"
/// - a meal: "lunch: turkey sandwich", "@dinner", "yogurt for a snack"
/// - a quick add: "500 kcal", "450 cal 30p 50c 12f", "30p 40c 10f"
public enum CommandBarParser {
    private static let mealWords: [String: String] = [
        "breakfast": "breakfast", "brekkie": "breakfast", "lunch": "lunch", "dinner": "dinner", "supper": "dinner",
        "snack": "snacks", "snacks": "snacks",
    ]
    private static let mealAlternation = "breakfast|brekkie|lunch|dinner|supper|snacks|snack"

    public static func parse(_ raw: String) -> CommandBarLine {
        var text = " " + raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) + " "
        var line = CommandBarLine()

        // meal: only in forms that can't be part of a food's name ("breakfast burrito" stays a food)
        for pattern in [#"@(\#(mealAlternation))\b"#, #"^\s*(\#(mealAlternation))\s*:"#, #"\bfor (?:a |an |my )?(\#(mealAlternation))\b"#] {
            if let (match, word) = firstMatch(pattern, in: text) {
                line.meal = mealWords[word]
                text.replaceSubrange(match, with: " ")
                break
            }
        }

        // quick add
        var kcal: Double?
        if let (match, num) = firstMatch(#"\b(\d+(?:\.\d+)?)\s*(?:kcal|kcals|cal|cals|calories)\b"#, in: text) {
            kcal = Double(num); text.replaceSubrange(match, with: " ")
        }
        // macros: "30p", "30g p", "30 protein" with calories; only the glued "30p" form without them, and then at least two of them
        let macroPattern = kcal != nil
            ? #"\b(\d+(?:\.\d+)?)\s*g?\s*(p|protein|c|carb|carbs|f|fat)\b"#
            : #"\b(\d+(?:\.\d+)?)g?(p|c|f)\b"#
        var macros: [String: Double] = [:]
        var macroRanges: [Range<String.Index>] = []
        for (range, groups) in allMatches(macroPattern, in: text) {
            guard let v = Double(groups[0]), let k = groups[1].first.map(String.init), macros[k] == nil else { continue }
            macros[k] = v; macroRanges.append(range)
        }
        if kcal != nil || macros.count >= 2 {
            text = removing(macroRanges, from: text)
            let p = macros["p"] ?? 0, c = macros["c"] ?? 0, f = macros["f"] ?? 0
            line.quickAdd = Nutrition(kcal: kcal ?? (p * 4 + c * 4 + f * 9), protein: p, carbs: c, fat: f)
        }

        line.items = DescribeParser.parse(text).compactMap(movingQuantity)
        return line
    }

    /// "chipotle bowl 1.5" / "big mac x2" / "2x hash brown": a count the describe grammar only reads in front of the food.
    static func movingQuantity(_ item: ParsedFoodItem) -> ParsedFoodItem? {
        var item = item
        var words = item.query.split(separator: " ").map(String.init)
        guard item.unit == nil, item.quantity == 1, !words.isEmpty else { return item.query.isEmpty ? nil : item }
        if words.count > 1, let q = count(words[words.count - 1]) { words.removeLast(); item.quantity = q }
        else if words.count > 1, let q = count(words[0]) { words.removeFirst(); item.quantity = q }
        item.query = words.joined(separator: " ")
        return item.query.isEmpty ? nil : item
    }

    /// "1.5", "x2", "2x", "1/2"
    static func count(_ token: String) -> Double? {
        var t = token
        if t.hasPrefix("x") { t.removeFirst() } else if t.hasSuffix("x") { t.removeLast() }
        if let d = Double(t), d > 0 { return d }
        let p = t.split(separator: "/")
        if p.count == 2, let n = Double(p[0]), let d = Double(p[1]), d > 0, n > 0 { return n / d }
        return nil
    }

    // MARK: regex helpers

    /// `s` with each range blanked out (built from the gaps, so no index is reused after a mutation).
    private static func removing(_ ranges: [Range<String.Index>], from s: String) -> String {
        var out = "", cursor = s.startIndex
        for r in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) where r.lowerBound >= cursor {
            out += s[cursor..<r.lowerBound]; out += " "; cursor = r.upperBound
        }
        return out + s[cursor...]
    }

    private static func firstMatch(_ pattern: String, in s: String) -> (Range<String.Index>, String)? {
        guard let m = allMatches(pattern, in: s).first, let g = m.1.first else { return nil }
        return (m.0, g)
    }

    private static func allMatches(_ pattern: String, in s: String) -> [(Range<String.Index>, [String])] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            guard let whole = Range(m.range, in: s) else { return nil }
            let groups = (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
            return (whole, groups)
        }
    }
}

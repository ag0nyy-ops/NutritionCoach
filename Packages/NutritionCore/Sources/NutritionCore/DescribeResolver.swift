import Foundation

/// Turns a parsed item ("2 chicken breasts", "a cup of rice") plus the food it matched into grams.
public enum DescribeResolver {
    private static let pieceGrams: [(keys: [String], grams: Double)] = [
        (["chicken", "breast"], 170), (["egg"], 50), (["banana"], 118), (["apple"], 182), (["orange"], 131), (["avocado"], 150),
        (["bacon"], 8), (["bread"], 28), (["toast"], 28), (["pizza"], 107), (["cheese"], 21), (["ham"], 28), (["turkey", "slice"], 28),
        (["tortilla"], 49), (["bagel"], 105), (["pancake"], 38), (["waffle"], 75), (["potato"], 173), (["tomato"], 123), (["onion"], 110),
        (["sausage"], 68), (["hot", "dog"], 52), (["cookie"], 30), (["tablespoon"], 15),
    ]
    private static let gramsPerCup: [(keys: [String], grams: Double)] = [
        (["rice", "cooked"], 158), (["rice"], 185), (["oatmeal"], 234), (["oat"], 81), (["pasta", "cooked"], 140), (["milk"], 244),
        (["yogurt"], 245), (["flour"], 125), (["sugar"], 200), (["oil"], 216), (["butter"], 227), (["peanut", "butter"], 258),
        (["broccoli"], 91), (["spinach"], 30), (["berries"], 148), (["blueberries"], 148), (["strawberries"], 152), (["cereal"], 40),
        (["beans"], 172), (["water"], 237), (["juice"], 248), (["cottage", "cheese"], 226),
    ]

    private static func lookup(_ table: [(keys: [String], grams: Double)], _ name: String) -> Double? {
        let w = Set(FoodText.words(name))
        return table.filter { $0.keys.allSatisfy(w.contains) }.max { $0.keys.count < $1.keys.count }?.grams   // most specific wins
    }
    public static func typicalPieceGrams(_ name: String) -> Double? { lookup(pieceGrams, name) }
    public static func typicalCupGrams(_ name: String) -> Double? { lookup(gramsPerCup, name) }

    /// - Returns: grams, and whether it's an estimate (a density or piece weight we had to guess).
    public static func grams(for item: ParsedFoodItem, matched: FoodCandidate) -> (grams: Double, estimated: Bool) {
        let q = item.quantity
        let names = item.query + " " + matched.name
        // a menu item with no published weight: its numbers are per item (on a nominal 100 g), so a count is that many items and a weight is one item
        if matched.isWeightless { return item.unit == nil || item.unit == .serving ? (q * 100, false) : (100, true) }
        // a size the database lists a portion for ("medium fries", "2 large eggs"): that portion, not a guess
        if let size = item.size, item.unit == nil || item.unit == .serving || item.unit == .piece, let p = DescribeMatching.portion(size, of: matched) {
            return (q * p.grams, false)
        }
        if let unit = item.unit {
            if let g = unit.gramsPerUnit { return (q * g, false) }
            if let ml = unit.millilitersPerUnit {
                if let cup = typicalCupGrams(names) { return (q * ml / 240 * cup, false) }
                return (q * ml, true)                                   // water-like density guess
            }
            if unit == .serving { return (q * matched.servingGrams, false) }
        }
        // a count ("2 chicken breasts", "3 slices of bacon", "1 protein shake")
        if let piece = typicalPieceGrams(names) { return (q * piece, false) }
        if matched.servingGrams != 100 { return (q * matched.servingGrams, false) }   // a real label serving (a bottle, a bar)
        return (q * 100, true)
    }
}

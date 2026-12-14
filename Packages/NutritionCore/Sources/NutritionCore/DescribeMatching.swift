import Foundation

/// Picks, from search results, the food a described item means, and its portion. The on-device model (or the rule parser) only says what
/// was eaten and how much in words; every number comes from the database entry chosen here.
///
/// "1 serving of fries" once logged 740 kcal: the search put a chain's combo ("Veggie Burger w/ French Fries") or a loaded fries dish near
/// the top, and a menu item's "serving" is the whole item. A plain food asked for plainly should match the plain food.
public enum DescribeMatching {
    /// Words that make a dish more than the food named: only fine when the description says them too.
    static let comboWords: Set<String> = ["w", "with", "combo", "meal", "box", "platter", "bundle", "loaded", "chili", "smothered", "topped",
                                          "stuffed", "supreme", "deluxe", "bucket", "family", "party", "tray", "kit", "sandwich", "burger", "wrap"]

    /// The pool reordered so a plain description gets a plain food. Stable: equal candidates keep the search order.
    public static func rerank(_ pool: [FoodCandidate], for item: ParsedFoodItem) -> [FoodCandidate] {
        let said = Set(FoodText.words(FoodText.normalize(item.query + " " + item.brand)))
        func penalty(_ c: FoodCandidate) -> Int {
            if c.isFavorite || c.useCount > 0 { return 0 }                      // something you have logged before stays where search put it
            let words = Set(FoodText.words(FoodText.normalize(c.name)))
            var p = 0
            if !words.subtracting(said).isDisjoint(with: comboWords) { p += 2 }
            let brandWords = Set(FoodText.words(FoodText.normalize(c.brand))).filter { $0.count > 2 }
            let namesBrand = !brandWords.isEmpty && !brandWords.isDisjoint(with: said)
            if c.resolvedKind == .restaurant || c.resolvedKind.isPackaged, !brandWords.isEmpty, !namesBrand { p += 1 }   // a chain or brand nobody named
            if let size = item.size, c.resolvedKind == .restaurant {
                if hasSize(size, in: c.name + " " + c.servingLabel) { p -= 1 } else if PortionSize.named(in: c.name) != nil { p += 1 }
            }
            return p
        }
        return pool.enumerated().sorted { a, b in
            let (pa, pb) = (penalty(a.element), penalty(b.element))
            return pa != pb ? pa < pb : a.offset < b.offset
        }.map(\.element)
    }

    static func hasSize(_ size: PortionSize, in text: String) -> Bool { PortionSize.named(in: text) == size }

    /// The database's own portion of a size ("1 medium" for medium), among a food's servings.
    public static func portion(_ size: PortionSize, of food: FoodCandidate) -> Serving? {
        // read the label without its parentheses: "1 large (180 g)" is large, "cup (4.86 large eggs)" is a cup; the plainest label wins
        ([food.serving] + food.servings).filter { !$0.isPer100g && hasSize(size, in: outside($0.label)) }
            .min { a, b in
                // the size's own word first ("1 extra large" over "1 jumbo"), then the plainest label
                let (ka, kb) = (rank(size, a), rank(size, b))
                return ka != kb ? ka < kb : outside(a.label).count < outside(b.label).count
            }
    }

    private static func rank(_ size: PortionSize, _ s: Serving) -> Int {
        (" " + FoodText.normalize(outside(s.label)) + " ").contains(" " + FoodText.normalize(size.words[0]) + " ") ? 0 : 1
    }

    static func outside(_ label: String) -> String {
        label.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
    }

    /// True when one item's calories are high enough that the portion is worth a second look (a "serving" of something that turned
    /// out to be a platter). Shown as a check-this mark, never changed silently.
    public static func needsCheck(kcal: Double, item: ParsedFoodItem) -> Bool {
        guard item.quantity <= 1, item.unit == nil || item.unit == .serving || item.unit == .piece else { return false }
        return kcal > 650
    }
}

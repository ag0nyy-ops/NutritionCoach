import Foundation

/// Raw vs cooked weights. Meat loses water when cooked (a cooked gram is denser), rice and pasta gain it.
/// `yield` = cooked grams per raw gram, so the same food has different nutrition per gram raw vs cooked.
public enum Cooking {
    /// Nutrition per 100 g of a food that `base` describes in `baseState`, as it would be when weighed in `desired`.
    /// No yield (or an unknown state) means we can't convert and the base is returned unchanged.
    public static func per100g(_ base: Nutrition, from baseState: FoodState, to desired: FoodState, yield: Double) -> Nutrition {
        base.scaled(by: massFactor(from: baseState, to: desired, yield: yield))
    }

    /// Multiplier for per-gram amounts when the weighing state changes (1 when it can't be converted).
    public static func massFactor(from baseState: FoodState, to desired: FoodState, yield: Double) -> Double {
        guard yield > 0, baseState != .none, desired != .none, baseState != desired else { return 1 }
        return baseState == .raw ? 1 / yield : yield
    }

    /// "…, raw" / "…, roasted" in a database name tells us which state its numbers describe.
    public static func guessState(from name: String) -> FoodState {
        let w = Set(FoodText.words(name))
        if !w.isDisjoint(with: ["raw", "uncooked", "dry"]) { return .raw }
        if !w.isDisjoint(with: ["cooked", "roasted", "grilled", "boiled", "baked", "fried", "steamed", "broiled", "braised", "stewed", "pan"]) { return .cooked }
        return .none
    }

    private static let yields: [(keys: [String], yield: Double)] = [
        (["bacon"], 0.35),
        (["shrimp", "prawn"], 0.78),
        (["salmon", "tuna", "cod", "tilapia", "fish", "halibut", "trout"], 0.80),
        (["chicken", "turkey", "poultry", "duck"], 0.75),
        (["beef", "steak", "pork", "lamb", "veal", "bison", "venison", "ground", "sausage", "burger"], 0.72),
        (["rice"], 2.8), (["quinoa"], 2.7), (["oat", "oatmeal"], 2.5), (["pasta", "spaghetti", "noodle", "macaroni"], 2.3),
        (["lentil", "bean", "chickpea"], 2.4),
    ]

    /// Typical cooked/raw weight ratio for common foods; nil when we have no sensible guess.
    public static func defaultYield(for name: String) -> Double? {
        let w = Set(FoodText.words(name))
        return yields.first { !w.isDisjoint(with: $0.keys) }?.yield
    }

    /// Meats and fish are weighed raw by default.
    public static func defaultsToRaw(_ name: String) -> Bool {
        guard let y = defaultYield(for: name), y < 1 else { return false }
        return true
    }
}

/// A recipe: ingredients weighed in, the finished dish weighed after cooking, split into servings.
public enum RecipeMath {
    public static func total(_ ingredients: [(per100g: Nutrition, grams: Double)]) -> Nutrition {
        ingredients.reduce(Nutrition()) { $0 + $1.per100g.forGrams($1.grams) }
    }
    /// Per 100 g of the finished dish, so it can be logged by grams of the cooked result.
    public static func per100g(total: Nutrition, cookedGrams: Double) -> Nutrition {
        cookedGrams > 0 ? total.scaled(by: 100 / cookedGrams) : Nutrition()
    }
    public static func servingGrams(cookedGrams: Double, servings: Double) -> Double {
        servings > 0 ? cookedGrams / servings : cookedGrams
    }
}

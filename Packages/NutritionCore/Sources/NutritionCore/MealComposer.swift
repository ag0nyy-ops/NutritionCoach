import Foundation

/// The three home-cooking modes of the meal generator; the fourth, fast food, picks from chain menus (`FastFoodComposer`).
public enum MealMode: String, Sendable, CaseIterable, Identifiable {
    case lots, little, instant, fastFood
    public var id: String { rawValue }
    public var title: String { switch self { case .lots: "Lots of steps"; case .little: "Little steps"; case .instant: "Instant"; case .fastFood: "Fast food" } }
    public var subtitle: String {
        switch self {
        case .lots: "A real cooked recipe, start to finish"
        case .little: "Quick prep, a few ingredients"
        case .instant: "No cooking: grab, assemble, eat"
        case .fastFood: "A meal from any chain's menu"
        }
    }
    public var symbol: String { switch self { case .lots: "frying.pan"; case .little: "timer"; case .instant: "bolt.fill"; case .fastFood: "takeoutbag.and.cup.and.straw.fill" } }
}

/// A recipe from `data/meal-recipes.json`.
public struct RecipeTemplate: Decodable, Sendable, Equatable {
    public struct Ingredient: Decodable, Sendable, Equatable { public let label: String, prefix: String, grams: Double }
    public let meal: String, mode: String, title: String, minutes: Int
    public let steps: [String]
    public let ingredients: [Ingredient]

    public static func load(_ data: Data) throws -> [RecipeTemplate] {
        struct File: Decodable { let recipes: [RecipeTemplate] }
        return try JSONDecoder().decode(File.self, from: data).recipes
    }
}

/// A food an ingredient resolved to: its numbers per 100 g, and the database entry (or one of your own foods) it came from.
public struct ResolvedFood: Sendable, Equatable {
    public let candidate: FoodCandidate
    public init(candidate: FoodCandidate) { self.candidate = candidate }
}

public struct MealPart: Identifiable, Sendable, Equatable {
    public var id: String { label }
    public let label: String
    public let candidate: FoodCandidate
    public let grams: Double            // grams, or 1 for a whole menu item
    public let nutrition: Nutrition
    public let micros: NutrientAmounts
    public let isMenuItem: Bool
    public var amountText: String { isMenuItem ? "1 item" : "\(Int(grams.rounded())) g" }
}

public struct GeneratedMeal: Sendable, Equatable {
    public let mode: MealMode
    public let title: String
    public let minutes: Int?
    public let steps: [String]
    public let parts: [MealPart]
    public var total: Nutrition { parts.reduce(Nutrition()) { $0 + $1.nutrition } }
    public var micros: NutrientAmounts { parts.reduce(into: [:]) { acc, p in for (k, v) in p.micros { acc[k, default: 0] += v } } }
    /// Every listed nutrient of the meal in the log's own keys, for the day's limits.
    public var amounts: NutrientAmounts {
        var m = micros; let n = total
        for (k, v) in [("sodium", n.sodiumMg), ("saturatedFat", n.satFat), ("cholesterol", n.cholesterolMg), ("fiber", n.fiber), ("sugar", n.sugar)] where v > 0 { m[k] = v }
        return m
    }
}

public enum MealComposer {
    private static func part(_ ing: RecipeTemplate.Ingredient, _ f: ResolvedFood, scale: Double) -> MealPart {
        let raw = ing.grams * scale
        let g = raw >= 20 ? (raw / 5).rounded() * 5 : max(1, raw.rounded())
        let n = f.candidate.per100g.forGrams(g)
        return MealPart(label: ing.label, candidate: f.candidate, grams: g, nutrition: n, micros: NutrientMath.scaled(f.candidate.micros, by: g / 100), isMenuItem: false)
    }

    /// A recipe for `meal` in `mode`, scaled to fit the budget, or nil when nothing fits. When the meal has nothing in that mode that fits, the nearest mode
    /// is tried (lots → little → instant). `resolve` finds the food for an ingredient (your own food first, else the database); a recipe with an
    /// ingredient that doesn't resolve is skipped, not guessed at. `seed` picks among the ones that fit, preferring ones that need little scaling.
    public static func compose(mode: MealMode, meal: String, templates: [RecipeTemplate], budget: MealBudget, seed: UInt64,
                               resolve: (RecipeTemplate.Ingredient) -> ResolvedFood?) -> GeneratedMeal? {
        guard budget.room >= 100, mode != .fastFood else { return nil }
        var rng = SplitMix(seed: seed)
        let order: [MealMode] = { switch mode { case .lots: [.lots, .little, .instant]; case .little: [.little, .instant, .lots]; default: [.instant, .little, .lots] } }()
        for m in order {
            var fits: [(GeneratedMeal, Double)] = []
            for t in templates.filter({ $0.meal == meal && $0.mode == m.rawValue }).shuffled(using: &rng) {
                let foods = t.ingredients.map { ($0, resolve($0)) }
                guard foods.allSatisfy({ $0.1 != nil }) else { continue }
                let base = foods.reduce(0.0) { $0 + $1.1!.candidate.per100g.forGrams($1.0.grams).kcal }
                guard base > 0 else { continue }
                let ratio = budget.room * 0.97 / base
                var s = min(1.8, max(0.5, ratio))
                var g: GeneratedMeal
                repeat {
                    g = GeneratedMeal(mode: m, title: t.title, minutes: t.minutes, steps: t.steps, parts: foods.map { part($0.0, $0.1!, scale: s) })
                    let n = g.total
                    if n.kcal <= budget.room && budget.breach(n, micros: g.micros) == nil { break }
                    s -= 0.1
                } while s >= 0.45
                let n = g.total
                guard n.kcal <= budget.room, budget.breach(n, micros: g.micros) == nil else { continue }
                if let pr = budget.proteinRoom, n.protein > pr { continue }
                fits.append((g, ratio))
            }
            if let best = fits.first(where: { $0.1 >= 0.75 && $0.1 <= 1.35 }) ?? fits.first { return best.0 }
        }
        return nil
    }
}

/// Fast food from the chain data: one main item from the menu and, with room left, a side.
public enum FastFoodComposer {
    private static let notMain = ["drink", "beverage", "coffee", "tea", "shake", "smoothie", "dessert", "sweet", "treat", "sauce", "dressing", "condiment", "dip",
                                  "kid", "side", "fries", "extra", "add-on", "topping", "ice cream", "cookie", "pastry", "donut", "bakery", "snack", "soda", "juice",
                                  "milk", "frozen", "cake", "pie", "bite", "mini", "bulk", "catering", "party", "sample"]
    private static let sideWords = ["side", "fries"]

    public static func compose(menu: ChainBuilderMenu, meal: String, budget: MealBudget, seed: UInt64) -> GeneratedMeal? {
        guard budget.room >= 150 else { return nil }
        let breakfast = meal == "breakfast"
        func sect(_ i: BuilderItem) -> String { i.section.lowercased() }
        let mains = menu.items.filter { i in
            let s = sect(i)
            return i.nutrition.kcal >= budget.room * 0.3 && i.nutrition.kcal <= budget.room && i.nutrition.protein >= 12
                && !notMain.contains { s.contains($0) } && (breakfast || !s.contains("breakfast")) && !i.name.lowercased().contains("kid")
        }
        let sides = menu.items.filter { i in sideWords.contains { sect(i).contains($0) } && i.nutrition.kcal >= 60 && !sect(i).contains("kid") }
        guard !mains.isEmpty else { return nil }
        var rng = SplitMix(seed: seed)
        let ranked = mains.sorted { $0.nutrition.protein / max($0.nutrition.kcal, 1) > $1.nutrition.protein / max($1.nutrition.kcal, 1) }
        let pool = Array(ranked.prefix(max(6, ranked.count / 3)))
        for main in pool.shuffled(using: &rng) {
            var items = [main]
            let left = budget.room - main.nutrition.kcal
            if let side = sides.filter({ $0.nutrition.kcal <= left }).shuffled(using: &rng).first { items.append(side) }
            for list in [items, [main]] {
                let total = list.reduce(Nutrition()) { $0 + $1.nutrition }
                if total.kcal <= budget.room, budget.breach(total, micros: [:]) == nil, budget.proteinRoom.map({ total.protein <= $0 }) ?? true {
                    let parts = list.map { i -> MealPart in
                        let c = FoodCandidate(name: i.name, brand: menu.chain, source: .custom, per100g: i.nutrition, servingGrams: 100, servingLabel: "1 item")
                        return MealPart(label: i.name, candidate: c, grams: 1, nutrition: i.nutrition, micros: [:], isMenuItem: true)
                    }
                    return GeneratedMeal(mode: .fastFood, title: menu.chain, minutes: nil, steps: [], parts: parts)
                }
            }
        }
        return nil
    }
}

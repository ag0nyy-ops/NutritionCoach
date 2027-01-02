import Foundation

/// A nutrient you can look up the best ways to get.
public enum TopNutrient: String, CaseIterable, Identifiable, Sendable {
    case protein, fiber, iron, calcium, potassium, magnesium, vitaminC, vitaminD, vitaminB12
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .protein: "Protein"; case .fiber: "Fiber"; case .iron: "Iron"; case .calcium: "Calcium"; case .potassium: "Potassium"
        case .magnesium: "Magnesium"; case .vitaminC: "Vitamin C"; case .vitaminD: "Vitamin D"; case .vitaminB12: "Vitamin B12"
        }
    }
    public var unit: String {
        switch self { case .protein, .fiber: "g"; case .vitaminD, .vitaminB12: "mcg"; default: "mg" }
    }
    public func per100g(_ food: FoodCandidate) -> Double {
        switch self { case .protein: food.per100g.protein; case .fiber: food.per100g.fiber; default: food.micros[rawValue] ?? 0 }
    }
}

/// A normal food from the hand-picked list (Resources/top-foods.json). Its numbers come from the USDA row `key`.
public struct TopFood: Decodable, Sendable, Identifiable, Equatable {
    public let key, name: String
    public let grams: Double
    public let portion: String
    /// Allergy, condition and diet tags this food is not for.
    public let not: [String]?
    public var id: String { key }

    public static let all: [TopFood] = Bundle.module.url(forResource: "top-foods", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([TopFood].self, from: $0) } ?? []

    public struct Ranked: Sendable, Identifiable, Equatable {
        public let food: TopFood
        /// In one portion.
        public let amount: Double
        public let kcal: Double
        public var id: String { food.key }
    }

    /// The five with the most of `nutrient` in a normal portion, leaving out what the person can't or won't eat.
    public static func best(_ nutrient: TopNutrient, profile: ScoreProfile = .init(), foods: [TopFood] = TopFood.all,
                            find: (String) -> FoodCandidate?) -> [Ranked] {
        foods.compactMap { f -> Ranked? in
            if let not = f.not, not.contains(where: profile.tags.contains) { return nil }
            if profile.words.contains(where: { !$0.isEmpty && f.name.localizedCaseInsensitiveContains($0) }) { return nil }
            guard let food = find(f.key) else { return nil }
            let amount = nutrient.per100g(food) * f.grams / 100
            return amount > 0 ? Ranked(food: f, amount: amount, kcal: food.per100g.kcal * f.grams / 100) : nil
        }
        .sorted { ($0.amount, $1.food.name) > ($1.amount, $0.food.name) }
        .prefix(5).map { $0 }
    }
}

/// What the last couple of weeks of eating add up to: ingredients worth watching, and the good things eaten most.
public struct KnowledgeDigest: Sendable, Equatable {
    public struct Eaten: Sendable {
        public var name: String
        public var times: Int
        public var score: Int?
        public var ingredients: [String]          // ingredient-list ids
        public init(name: String, times: Int, score: Int?, ingredients: [String]) {
            self.name = name; self.times = times; self.score = score; self.ingredients = ingredients
        }
    }
    public struct Hit: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let times: Int
        public let foods: [String]
    }
    /// Ranked by how often times how much it matters. Added sugars are one line ("sugar").
    public var watch: [Hit] = []
    /// Foods scoring 80 or more, most eaten first.
    public var good: [Hit] = []

    public init(_ eaten: [Eaten], base: IngredientBase = .bundled) {
        var found: [String: (weight: Double, times: Int, foods: [String])] = [:]
        for food in eaten {
            var keys = Set<String>()
            for id in food.ingredients {
                guard let e = base[id] else { continue }
                if e.category == "sugar_added" { keys.insert("sugar") }
                else if e.concern > .none { keys.insert(e.id) }
            }
            for key in keys {
                let concern = base[key]?.concern ?? .strong
                let weight: Double = key == "sugar" || key == "salt" ? 1.5 : concern == .strong ? 3 : concern == .mixed ? 2 : 1
                var v = found[key] ?? (weight, 0, [])
                v.times += food.times
                if !v.foods.contains(food.name) { v.foods.append(food.name) }
                found[key] = v
            }
        }
        watch = found.sorted { ($0.value.weight * Double($0.value.times), $1.key) > ($1.value.weight * Double($1.value.times), $0.key) }
            .prefix(6).map { Hit(id: $0.key, name: $0.key == "sugar" ? "Added sugar" : base[$0.key]?.name ?? $0.key, times: $0.value.times, foods: $0.value.foods) }
        good = eaten.filter { ($0.score ?? 0) >= 80 }.sorted { ($0.times, $1.name) > ($1.times, $0.name) }
            .prefix(6).map { Hit(id: $0.name, name: $0.name, times: $0.times, foods: []) }
    }
}

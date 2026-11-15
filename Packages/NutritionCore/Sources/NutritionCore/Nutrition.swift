import Foundation

public enum FoodSource: String, Codable, CaseIterable, Sendable { case off, usda, custom, recipe, restaurant }
public enum FoodState: String, Codable, CaseIterable, Sendable { case none, raw, cooked }

/// Energy and nutrients for some amount of food (per 100 g, per serving, or a logged total).
public struct Nutrition: Codable, Hashable, Sendable {
    public var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0
    public var fiber = 0.0, sugar = 0.0, sodiumMg = 0.0
    public var satFat = 0.0, cholesterolMg = 0.0
    public init() {}
    public init(kcal: Double, protein: Double, carbs: Double, fat: Double,
                fiber: Double = 0, sugar: Double = 0, sodiumMg: Double = 0, satFat: Double = 0, cholesterolMg: Double = 0) {
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
        self.fiber = fiber; self.sugar = sugar; self.sodiumMg = sodiumMg; self.satFat = satFat; self.cholesterolMg = cholesterolMg
    }
    public func scaled(by k: Double) -> Nutrition {
        Nutrition(kcal: kcal * k, protein: protein * k, carbs: carbs * k, fat: fat * k,
                  fiber: fiber * k, sugar: sugar * k, sodiumMg: sodiumMg * k, satFat: satFat * k, cholesterolMg: cholesterolMg * k)
    }
    public static func + (a: Nutrition, b: Nutrition) -> Nutrition {
        Nutrition(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat,
                  fiber: a.fiber + b.fiber, sugar: a.sugar + b.sugar, sodiumMg: a.sodiumMg + b.sodiumMg,
                  satFat: a.satFat + b.satFat, cholesterolMg: a.cholesterolMg + b.cholesterolMg)
    }
}

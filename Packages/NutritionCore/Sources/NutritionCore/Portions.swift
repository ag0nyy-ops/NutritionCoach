import Foundation

public enum PortionUnit: String, Codable, CaseIterable, Sendable {
    case grams, ounces, servings
    public var label: String { switch self { case .grams: "g"; case .ounces: "oz"; case .servings: "serving" } }
}

public enum Mass {
    public static let gramsPerOunce = 28.349523125
    public static let gramsPerPound = 453.59237
}

/// An amount of food as the user typed it. Everything is stored as grams; the unit is kept for display.
public struct Portion: Sendable, Equatable {
    public var unit: PortionUnit
    public var amount: Double
    public init(_ unit: PortionUnit, _ amount: Double) { self.unit = unit; self.amount = amount }

    public func grams(servingGrams: Double) -> Double {
        switch unit {
        case .grams: amount
        case .ounces: amount * Mass.gramsPerOunce
        case .servings: amount * servingGrams
        }
    }

    /// The same weight expressed in another unit.
    public static func convert(grams: Double, to unit: PortionUnit, servingGrams: Double) -> Double {
        switch unit {
        case .grams: grams
        case .ounces: grams / Mass.gramsPerOunce
        case .servings: servingGrams > 0 ? grams / servingGrams : 0
        }
    }
}

public extension Nutrition {
    /// Nutrition for `grams` of a food with this per-100 g profile.
    func forGrams(_ grams: Double) -> Nutrition { scaled(by: grams / 100) }
}

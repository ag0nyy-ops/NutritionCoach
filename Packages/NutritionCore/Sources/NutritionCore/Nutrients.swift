import Foundation

public enum NutrientUnit: String, Sendable, Codable {
    case g, mg, mcg
    /// Grams in one of this unit.
    public var inGrams: Double { switch self { case .g: 1; case .mg: 1e-3; case .mcg: 1e-6 } }
    /// Converts `value` from `unit` into this unit.
    public func convert(_ value: Double, from unit: NutrientUnit) -> Double { value * unit.inGrams / inGrams }
}

public enum NutrientGroup: String, Sendable, CaseIterable { case carbs = "Carbohydrates", fats = "Fats", minerals = "Minerals", vitamins = "Vitamins", other = "Other" }

/// Everything beyond calories/protein/carbs/fat that a food can list, with where each number comes from and goes to.
/// A nutrient missing from a food's panel means "not listed", which is different from 0.
public enum Nutrient: String, CaseIterable, Sendable, Codable, Identifiable {
    case fiber, sugar, addedSugar
    case saturatedFat, monounsaturatedFat, polyunsaturatedFat, transFat, cholesterol
    case sodium, potassium, chloride, calcium, iron, magnesium, zinc, phosphorus, selenium, copper, manganese, iodine
    case vitaminA, vitaminC, vitaminD, vitaminE, vitaminK, thiamin, riboflavin, niacin, vitaminB6, folate, vitaminB12, pantothenicAcid, biotin
    case caffeine

    public var id: String { rawValue }

    private struct Info { let name: String; let unit: NutrientUnit; let dv: Double?; let group: NutrientGroup; let usda: Int?; let off: String?; let hk: String? }

    private var info: Info {
        switch self {
        case .fiber: Info(name: "Fiber", unit: .g, dv: 28, group: .carbs, usda: 1079, off: "fiber", hk: "DietaryFiber")
        case .sugar: Info(name: "Sugars", unit: .g, dv: nil, group: .carbs, usda: 2000, off: "sugars", hk: "DietarySugar")
        case .addedSugar: Info(name: "Added sugars", unit: .g, dv: 50, group: .carbs, usda: 1235, off: "added-sugars", hk: nil)
        case .saturatedFat: Info(name: "Saturated fat", unit: .g, dv: 20, group: .fats, usda: 1258, off: "saturated-fat", hk: "DietaryFatSaturated")
        case .monounsaturatedFat: Info(name: "Monounsaturated fat", unit: .g, dv: nil, group: .fats, usda: 1292, off: "monounsaturated-fat", hk: "DietaryFatMonounsaturated")
        case .polyunsaturatedFat: Info(name: "Polyunsaturated fat", unit: .g, dv: nil, group: .fats, usda: 1293, off: "polyunsaturated-fat", hk: "DietaryFatPolyunsaturated")
        case .transFat: Info(name: "Trans fat", unit: .g, dv: nil, group: .fats, usda: 1257, off: "trans-fat", hk: nil)
        case .cholesterol: Info(name: "Cholesterol", unit: .mg, dv: 300, group: .fats, usda: 1253, off: "cholesterol", hk: "DietaryCholesterol")
        case .sodium: Info(name: "Sodium", unit: .mg, dv: 2300, group: .minerals, usda: 1093, off: "sodium", hk: "DietarySodium")
        case .potassium: Info(name: "Potassium", unit: .mg, dv: 4700, group: .minerals, usda: 1092, off: "potassium", hk: "DietaryPotassium")
        case .chloride: Info(name: "Chloride", unit: .mg, dv: 2300, group: .minerals, usda: 1088, off: "chloride", hk: "DietaryChloride")
        case .calcium: Info(name: "Calcium", unit: .mg, dv: 1300, group: .minerals, usda: 1087, off: "calcium", hk: "DietaryCalcium")
        case .iron: Info(name: "Iron", unit: .mg, dv: 18, group: .minerals, usda: 1089, off: "iron", hk: "DietaryIron")
        case .magnesium: Info(name: "Magnesium", unit: .mg, dv: 420, group: .minerals, usda: 1090, off: "magnesium", hk: "DietaryMagnesium")
        case .zinc: Info(name: "Zinc", unit: .mg, dv: 11, group: .minerals, usda: 1095, off: "zinc", hk: "DietaryZinc")
        case .phosphorus: Info(name: "Phosphorus", unit: .mg, dv: 1250, group: .minerals, usda: 1091, off: "phosphorus", hk: "DietaryPhosphorus")
        case .selenium: Info(name: "Selenium", unit: .mcg, dv: 55, group: .minerals, usda: 1103, off: "selenium", hk: "DietarySelenium")
        case .copper: Info(name: "Copper", unit: .mg, dv: 0.9, group: .minerals, usda: 1098, off: "copper", hk: "DietaryCopper")
        case .manganese: Info(name: "Manganese", unit: .mg, dv: 2.3, group: .minerals, usda: 1101, off: "manganese", hk: "DietaryManganese")
        case .iodine: Info(name: "Iodine", unit: .mcg, dv: 150, group: .minerals, usda: 1100, off: "iodine", hk: "DietaryIodine")
        case .vitaminA: Info(name: "Vitamin A", unit: .mcg, dv: 900, group: .vitamins, usda: 1106, off: "vitamin-a", hk: "DietaryVitaminA")
        case .vitaminC: Info(name: "Vitamin C", unit: .mg, dv: 90, group: .vitamins, usda: 1162, off: "vitamin-c", hk: "DietaryVitaminC")
        case .vitaminD: Info(name: "Vitamin D", unit: .mcg, dv: 20, group: .vitamins, usda: 1114, off: "vitamin-d", hk: "DietaryVitaminD")
        case .vitaminE: Info(name: "Vitamin E", unit: .mg, dv: 15, group: .vitamins, usda: 1109, off: "vitamin-e", hk: "DietaryVitaminE")
        case .vitaminK: Info(name: "Vitamin K", unit: .mcg, dv: 120, group: .vitamins, usda: 1185, off: "vitamin-k", hk: "DietaryVitaminK")
        case .thiamin: Info(name: "Thiamin (B1)", unit: .mg, dv: 1.2, group: .vitamins, usda: 1165, off: "vitamin-b1", hk: "DietaryThiamin")
        case .riboflavin: Info(name: "Riboflavin (B2)", unit: .mg, dv: 1.3, group: .vitamins, usda: 1166, off: "vitamin-b2", hk: "DietaryRiboflavin")
        case .niacin: Info(name: "Niacin (B3)", unit: .mg, dv: 16, group: .vitamins, usda: 1167, off: "vitamin-pp", hk: "DietaryNiacin")
        case .vitaminB6: Info(name: "Vitamin B6", unit: .mg, dv: 1.7, group: .vitamins, usda: 1175, off: "vitamin-b6", hk: "DietaryVitaminB6")
        case .folate: Info(name: "Folate (B9)", unit: .mcg, dv: 400, group: .vitamins, usda: 1190, off: "vitamin-b9", hk: "DietaryFolate")
        case .vitaminB12: Info(name: "Vitamin B12", unit: .mcg, dv: 2.4, group: .vitamins, usda: 1178, off: "vitamin-b12", hk: "DietaryVitaminB12")
        case .pantothenicAcid: Info(name: "Pantothenic acid (B5)", unit: .mg, dv: 5, group: .vitamins, usda: 1170, off: "pantothenic-acid", hk: "DietaryPantothenicAcid")
        case .biotin: Info(name: "Biotin (B7)", unit: .mcg, dv: 30, group: .vitamins, usda: 1176, off: "biotin", hk: "DietaryBiotin")
        case .caffeine: Info(name: "Caffeine", unit: .mg, dv: nil, group: .other, usda: 1057, off: "caffeine", hk: "DietaryCaffeine")
        }
    }

    public var displayName: String { info.name }
    public var unit: NutrientUnit { info.unit }
    /// FDA daily value in `unit`, where one exists (for the % bars).
    public var dailyValue: Double? { info.dv }
    public var group: NutrientGroup { info.group }
    public var usdaID: Int? { info.usda }
    /// Open Food Facts nutriment key prefix ("vitamin-c" -> "vitamin-c_100g"), values in grams.
    public var offKey: String? { info.off }
    /// HealthKit quantity type identifier suffix ("DietaryFiber" -> HKQuantityTypeIdentifierDietaryFiber); nil if Health has none.
    public var healthKitName: String? { info.hk }
    public static let byUSDAID: [Int: Nutrient] = Dictionary(uniqueKeysWithValues: allCases.compactMap { n in n.usdaID.map { ($0, n) } })
}

/// A set of listed nutrient amounts, keyed by `Nutrient.rawValue`, each in the nutrient's own unit.
/// Anything absent is "not listed".
public typealias NutrientAmounts = [String: Double]

public enum NutrientMath {
    public static func scaled(_ a: NutrientAmounts, by k: Double) -> NutrientAmounts { a.mapValues { $0 * k } }

    /// Sums panels. A nutrient is `partial` when some of the panels list it and some don't (the sum is then a lower bound).
    public static func sum(_ panels: [NutrientAmounts]) -> (values: NutrientAmounts, partial: Set<String>) {
        var values: NutrientAmounts = [:], counts: [String: Int] = [:]
        for p in panels { for (k, v) in p { values[k, default: 0] += v; counts[k, default: 0] += 1 } }
        return (values, Set(counts.filter { $0.value < panels.count }.keys))
    }

    /// Percent of the daily value (can exceed 100); nil if the nutrient has no DV or isn't listed.
    public static func percentDV(_ n: Nutrient, _ a: NutrientAmounts) -> Double? {
        guard let dv = n.dailyValue, let v = a[n.rawValue] else { return nil }
        return v / dv * 100
    }
}

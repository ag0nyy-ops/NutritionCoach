import Foundation
import SwiftData
import NutritionCore   // GoalKind lives there

// All properties have defaults and relationships are optional so the schema stays CloudKit-compatible.
// Weights are stored in kg, energy in kcal, mass in grams; unit conversion happens in the UI.

public enum Meal: String, Codable, CaseIterable, Sendable { case breakfast, lunch, dinner, snacks }
public enum BodyMetric: String, Codable, CaseIterable, Sendable { case bodyFat, leanMass }   // % / kg

@Model public final class WeightEntry {
    public var id = UUID()
    public var date = Date()
    public var kg = 0.0
    /// "manual" or "healthkit"
    public var source = "manual"
    /// The app/scale that wrote the Health sample ("Withings", "Renpho"...); empty for manual entries.
    public var sourceName = ""
    /// HKQuantitySample uuid, used to dedupe imports and avoid re-importing our own writes.
    public var healthKitUUID: UUID?
    public init(date: Date, kg: Double, source: String = "manual", healthKitUUID: UUID? = nil, sourceName: String = "") {
        self.date = date; self.kg = kg; self.source = source; self.healthKitUUID = healthKitUUID; self.sourceName = sourceName
    }
}

/// Body-fat % or lean mass (kg) read from Apple Health (e.g. written by a smart scale).
@Model public final class BodyMetricEntry {
    public var id = UUID()
    public var kind = BodyMetric.bodyFat
    public var date = Date()
    public var value = 0.0
    public var healthKitUUID: UUID?
    public var sourceName = ""
    public init(kind: BodyMetric, date: Date, value: Double, healthKitUUID: UUID? = nil, sourceName: String = "") {
        self.kind = kind; self.date = date; self.value = value; self.healthKitUUID = healthKitUUID; self.sourceName = sourceName
    }
}

@Model public final class FoodItem {
    public var id = UUID()
    public var name = ""
    public var brand = ""
    public var barcode: String?
    public var externalID: String?          // OFF code / USDA fdcId
    public var source = FoodSource.custom
    public var state = FoodState.none
    /// Nutrition per 100 g. Per-serving values are derived from `servingGrams`.
    public var per100g = Nutrition()
    public var servingGrams = 100.0
    public var servingLabel = "100 g"
    /// Cooked grams per raw gram (0 = unknown). Lets one food be weighed raw or cooked.
    public var cookedYield = 0.0
    /// Per 100 g, only the nutrients the source listed (absent = not listed). Keys are `Nutrient.rawValue`.
    public var micros: [String: Double] = [:]
    /// What you logged last time (so "log again" is one tap): amount in `lastUnit`, 0 = never.
    public var lastAmount = 0.0
    public var lastUnit = PortionUnit.servings
    public var lastPrep = FoodState.none
    /// Set for foods generated from a Recipe.
    public var recipeID: UUID?
    public var isFavorite = false
    public var useCount = 0
    public var lastUsed: Date?
    public init(name: String, source: FoodSource = .custom, per100g: Nutrition,
                servingGrams: Double = 100, servingLabel: String = "100 g", state: FoodState = .none) {
        self.name = name; self.source = source; self.per100g = per100g
        self.servingGrams = servingGrams; self.servingLabel = servingLabel; self.state = state
    }
    public var perServing: Nutrition { per100g.scaled(by: servingGrams / 100) }

    /// Listed nutrients per 100 g. Older custom foods stored fiber/sugar/sodium/sat fat/cholesterol only in `per100g`; those count as listed when > 0.
    public var panelPer100g: NutrientAmounts {
        var m = micros
        for (n, v) in [(Nutrient.fiber, per100g.fiber), (.sugar, per100g.sugar), (.sodium, per100g.sodiumMg), (.saturatedFat, per100g.satFat), (.cholesterol, per100g.cholesterolMg)]
        where m[n.rawValue] == nil && v > 0 { m[n.rawValue] = v }
        return m
    }

    /// Per-100 g nutrition when the food is weighed in `prep` (raw/cooked), via the cooked yield.
    public func per100g(as prep: FoodState) -> Nutrition {
        Cooking.per100g(per100g, from: state, to: prep, yield: cookedYield)
    }
    /// Raw/cooked can be switched only when we know both what the numbers describe and the yield.
    public var canSwitchPrep: Bool { state != .none && cookedYield > 0 }
}

@Model public final class LogEntry {
    public var id = UUID()
    public var food: FoodItem?
    /// Used instead of `food` for Quick Add (calories + macros only).
    public var quickAdd: Nutrition?
    public var grams = 0.0
    public var servings: Double?            // as entered, for display
    /// Whether `grams` were weighed raw or cooked (.none = the food's own state).
    public var prep = FoodState.none
    /// The unit and amount as typed ("8 oz"); `grams` is the source of truth for nutrition.
    public var unit = PortionUnit.grams
    public var amount = 0.0
    /// For entries with no food behind them (imported from Health): absolute listed nutrient amounts.
    public var extras: [String: Double] = [:]
    /// What an imported entry is called, and which app wrote it.
    public var title = ""
    public var sourceName = ""
    /// Set on entries imported from Apple Health, so they're never imported twice: "bundleID|id:<entry id>" for entries a linked app
    /// tags (Liquid's drinks, which follow edits and deletes there), else "bundleID|timestamp".
    public var healthKey: String?
    public var meal = Meal.snacks
    public var timestamp = Date()
    public var day = Date()                 // startOfDay(timestamp); indexed queries by day
    public init(food: FoodItem?, grams: Double, meal: Meal, timestamp: Date = .now, calendar: Calendar = .current) {
        self.food = food; self.grams = grams; self.meal = meal; self.timestamp = timestamp
        self.day = calendar.startOfDay(for: timestamp)
    }
    public var isImported: Bool { healthKey != nil }
    public var displayName: String { food?.name ?? (title.isEmpty ? "Quick Add" : title) }

    /// Listed nutrient amounts for this entry (absent = not listed).
    public var panel: NutrientAmounts {
        guard let food else { return extras }
        let k = grams / 100 * Cooking.massFactor(from: food.state, to: prep, yield: food.cookedYield)
        return NutrientMath.scaled(food.panelPer100g, by: k)
    }

    public var nutrition: Nutrition {
        if let quickAdd { return quickAdd }
        guard let food else { return Nutrition() }
        return food.per100g(as: prep).forGrams(grams)
    }
}

public struct RecipeIngredient: Codable, Hashable, Sendable {
    public var foodID: UUID
    public var name: String
    public var grams: Double
    public var total: Nutrition             // snapshot of this ingredient's nutrition at `grams`
    public init(foodID: UUID, name: String, grams: Double, total: Nutrition) {
        self.foodID = foodID; self.name = name; self.grams = grams; self.total = total
    }
}

@Model public final class Recipe {
    public var id = UUID()
    public var name = ""
    public var ingredients: [RecipeIngredient] = []
    /// Weight of the finished dish, so it can be logged by grams of the cooked result.
    public var cookedGrams = 0.0
    public var servings = 1.0
    public init(name: String, ingredients: [RecipeIngredient] = [], cookedGrams: Double = 0, servings: Double = 1) {
        self.name = name; self.ingredients = ingredients; self.cookedGrams = cookedGrams; self.servings = servings
    }
    public var total: Nutrition { ingredients.reduce(Nutrition()) { $0 + $1.total } }
    public var per100g: Nutrition { RecipeMath.per100g(total: total, cookedGrams: cookedGrams) }
    public var servingGrams: Double { RecipeMath.servingGrams(cookedGrams: cookedGrams, servings: servings) }
}

/// "Day complete" flag. Incomplete days are left out of the expenditure math (Phase 3).
@Model public final class DayStatus {
    public var day = Date()
    public var isComplete = false
    public init(day: Date, isComplete: Bool) { self.day = day; self.isComplete = isComplete }
}

@Model public final class DailyTarget {
    public var id = UUID()
    public var effectiveFrom = Date()
    public var kcal = 0.0
    public var protein = 0.0
    public var carbs = 0.0
    public var fat = 0.0
    /// Where the target came from: "manual" (typed by you), "plan" (goal setup), "checkin", "phase", "dietBreak".
    public var source = "manual"
    public init(effectiveFrom: Date, kcal: Double, protein: Double, carbs: Double, fat: Double) {
        self.effectiveFrom = effectiveFrom; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
    }
}

@Model public final class ExpenditureEstimate {
    public var id = UUID()
    public var date = Date()
    public var kcal = 0.0
    public var confidence = 0.0             // 0...1
    public init(date: Date, kcal: Double, confidence: Double) {
        self.date = date; self.kcal = kcal; self.confidence = confidence
    }
}

@Model public final class Goal {
    public var id = UUID()
    public var kind = GoalKind.lose
    public var startDate = Date()
    public var startKg = 0.0
    public var goalKg = 0.0
    /// Signed target rate, kg per week (negative = lose).
    public var rateKgPerWeek = 0.0
    public var isActive = true
    public init(kind: GoalKind, startKg: Double, goalKg: Double, rateKgPerWeek: Double, startDate: Date = .now) {
        self.kind = kind; self.startKg = startKg; self.goalKg = goalKg
        self.rateKgPerWeek = rateKgPerWeek; self.startDate = startDate
    }
}

@Model public final class CheckIn {
    public var id = UUID()
    public var date = Date()
    public var oldExpenditure = 0.0
    public var newExpenditure = 0.0
    public var oldKcal = 0.0
    public var newKcal = 0.0
    public var trendKg = 0.0
    /// nil = pending, true = accepted, false = kept current targets.
    public var accepted: Bool?
    /// The `CheckInProposal` (JSON) behind this check-in: headline, reasons, macros.
    public var proposalJSON = ""
    /// The target row an accepted check-in created, so Undo can remove it.
    public var appliedTargetID: UUID?
    /// What the target was before this check-in changed it, for Undo.
    public var oldProtein = 0.0
    public var oldCarbs = 0.0
    public var oldFat = 0.0
    public var oldSource = ""
    public init(date: Date, oldExpenditure: Double, newExpenditure: Double, oldKcal: Double, newKcal: Double, trendKg: Double) {
        self.date = date; self.oldExpenditure = oldExpenditure; self.newExpenditure = newExpenditure
        self.oldKcal = oldKcal; self.newKcal = newKcal; self.trendKg = trendKg
    }
}

public enum NutritionSchema {
    public static let models: [any PersistentModel.Type] = [
        WeightEntry.self, BodyMetricEntry.self, FoodItem.self, LogEntry.self, Recipe.self,
        DailyTarget.self, DayStatus.self, ExpenditureEstimate.self, Goal.self, CheckIn.self,
    ]
}

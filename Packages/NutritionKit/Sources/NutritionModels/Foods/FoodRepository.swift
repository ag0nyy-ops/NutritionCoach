import Foundation
import SwiftData
import NutritionCore

/// Library + log operations on top of SwiftData. Everything here is main-actor and used by the screens.
@MainActor public enum FoodRepository {
    // MARK: candidates <-> library

    public static func candidate(_ f: FoodItem) -> FoodCandidate {
        FoodCandidate(localID: f.id, name: f.name, brand: f.brand, barcode: f.barcode, externalID: f.externalID, source: f.source,
                      state: f.state, per100g: f.per100g, servingGrams: f.servingGrams, servingLabel: f.servingLabel, cookedYield: f.cookedYield, micros: f.panelPer100g,
                      isFavorite: f.isFavorite, useCount: f.useCount, lastUsed: f.lastUsed)
    }

    /// Finds the library entry for a candidate (by id, barcode, or source id) or saves it as a new one.
    @discardableResult
    public static func upsert(_ c: FoodCandidate, context: ModelContext) -> FoodItem {
        let all = (try? context.fetch(FetchDescriptor<FoodItem>())) ?? []
        if let id = c.localID, let hit = all.first(where: { $0.id == id }) { return hit }
        let keys = Set(c.dedupeKeys)
        // Two database entries with different ids are different foods even under one name ("Big Mac" as McDonald's publishes it and as
        // USDA weighed it): only a shared barcode makes them the same. Merging them logged one food's numbers under the other's serving.
        if let hit = all.first(where: { f in
            let other = candidate(f)
            let distinct = c.externalID != nil && other.externalID != nil && (c.externalID != other.externalID || c.source != other.source)
            return !keys.filter { !distinct || $0.hasPrefix("bc:") }.isDisjoint(with: other.dedupeKeys)
        }) { return hit }
        let f = FoodItem(name: c.name, source: c.source, per100g: c.per100g, servingGrams: c.servingGrams, servingLabel: c.servingLabel, state: c.state)
        f.brand = c.brand; f.barcode = c.barcode; f.externalID = c.externalID
        f.cookedYield = c.cookedYield; f.micros = c.micros
        context.insert(f)
        return f
    }

    // MARK: meals and logging

    public static func defaultMeal(at date: Date = .now, calendar: Calendar = .current) -> Meal {
        let h = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        switch h { case ..<(10 * 60 + 30): return .breakfast; case ..<(15 * 60): return .lunch; case ..<(21 * 60): return .dinner; default: return .snacks }
    }

    /// The portion to prefill for a food: what you logged last time, else one serving (or 100 g).
    public static func defaultPortion(_ f: FoodItem) -> Portion {
        if f.lastAmount > 0 { return Portion(f.lastUnit, f.lastAmount) }
        return candidate(f).defaultPortion
    }

    /// Makes `s` the food's serving: the one you used last is the one it offers next time (and what "servings" count).
    public static func useServing(_ s: Serving, for f: FoodItem) {
        guard !s.isPer100g, s.grams > 0, s.grams != f.servingGrams || s.label != f.servingLabel else { return }
        f.servingGrams = s.grams; f.servingLabel = s.label
    }

    /// Logs an amount typed in front of a search ("2 eggs", "6 oz chicken breast") against the serving it resolved to.
    @discardableResult
    public static func log(_ item: FoodItem, quantity q: AppliedQuantity, meal: Meal, day: Date = .now, context: ModelContext, calendar: Calendar = .current) -> LogEntry {
        if q.unit == .servings { useServing(q.serving, for: item) }
        let prep = item.lastAmount > 0 && item.lastPrep != .none ? item.lastPrep : defaultPrep(item)
        return log(food: item, grams: q.grams, servings: q.unit == .servings ? q.amount : nil, prep: item.canSwitchPrep ? prep : .none,
                   unit: q.unit, amount: q.amount, meal: meal, day: day, context: context, calendar: calendar)
    }

    /// The prep (raw/cooked) a food defaults to: the state its numbers and its serving describe. ("Bacon, cooked", 1 slice 8 g, used to
    /// default to raw because it is a meat, which logged the cooked slice as raw weight: 15 kcal instead of 44.)
    public static func defaultPrep(_ f: FoodItem) -> FoodState { f.state }

    @discardableResult
    public static func log(food: FoodItem, grams: Double, servings: Double? = nil, prep: FoodState = .none,
                           unit: PortionUnit = .grams, amount: Double? = nil, meal: Meal, day: Date = .now,
                           context: ModelContext, calendar: Calendar = .current) -> LogEntry {
        let now = Date()
        let at = calendar.isDate(day, inSameDayAs: now) ? now : (calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day)
        let e = LogEntry(food: food, grams: grams, meal: meal, timestamp: at, calendar: calendar)
        e.servings = servings; e.prep = prep; e.unit = unit; e.amount = amount ?? grams
        food.useCount += 1; food.lastUsed = now
        food.lastAmount = e.amount; food.lastUnit = unit; food.lastPrep = prep
        context.insert(e)
        try? context.save()
        syncToHealth(e)
        return e
    }

    /// The one-tap add: logs a food you have eaten before with the amount and raw/cooked state you used last time (else one serving).
    @discardableResult
    public static func logAgain(_ item: FoodItem, meal: Meal, day: Date = .now, context: ModelContext, calendar: Calendar = .current) -> LogEntry {
        let portion = defaultPortion(item)
        let prep = item.lastAmount > 0 && item.lastPrep != .none ? item.lastPrep : defaultPrep(item)
        return log(food: item, grams: portion.grams(servingGrams: item.servingGrams), servings: portion.unit == .servings ? portion.amount : nil,
                   prep: item.canSwitchPrep ? prep : .none, unit: portion.unit, amount: portion.amount, meal: meal, day: day, context: context, calendar: calendar)
    }

    @discardableResult
    public static func quickAdd(_ n: Nutrition, meal: Meal, day: Date = .now, context: ModelContext, calendar: Calendar = .current) -> LogEntry {
        let now = Date()
        let at = calendar.isDate(day, inSameDayAs: now) ? now : (calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day)
        let e = LogEntry(food: nil, grams: 0, meal: meal, timestamp: at, calendar: calendar)
        e.quickAdd = n
        context.insert(e)
        try? context.save()
        syncToHealth(e)
        return e
    }

    /// Copies entries (a meal or a whole day) onto `day`, keeping each one's meal.
    @discardableResult
    public static func copy(_ entries: [LogEntry], to day: Date, meal: Meal? = nil, context: ModelContext, calendar: Calendar = .current) -> Int {
        for e in entries {
            let c = LogEntry(food: e.food, grams: e.grams, meal: meal ?? e.meal,
                             timestamp: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day, calendar: calendar)
            c.quickAdd = e.quickAdd; c.servings = e.servings; c.prep = e.prep; c.unit = e.unit; c.amount = e.amount
            c.extras = e.extras; c.title = e.title
            context.insert(c)
            syncToHealth(c)
        }
        try? context.save()
        return entries.count
    }

    // MARK: Apple Health

    private static func healthEntry(_ e: LogEntry) -> HealthFoodEntry {
        let n = e.nutrition
        // Weighed foods (not Quick Add, not recipes' raw totals) carry their water so Liquid can count it.
        let water = e.food == nil ? 0 : HealthNutrition.estimatedWaterML(grams: e.grams, nutrition: n)
        return HealthFoodEntry(id: e.id, name: e.displayName, date: e.timestamp, nutrition: n, panel: e.panel, waterML: water)
    }

    /// Writes (or rewrites) an entry to Health when Health is connected. Imported entries came from Health; they never go back.
    public static func syncToHealth(_ e: LogEntry) {
        guard !e.isImported, SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled) else { return }
        let h = healthEntry(e)
        Task { await HealthNutrition.write(h) }
    }

    /// Call before deleting an entry so its Health copy goes too.
    public static func removeFromHealth(_ e: LogEntry) {
        guard !e.isImported, SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled) else { return }
        let id = e.id
        Task { await HealthNutrition.remove(id: id) }
    }

    public static func setComplete(_ complete: Bool, day: Date, context: ModelContext, calendar: Calendar = .current) {
        let d = calendar.startOfDay(for: day)
        let all = (try? context.fetch(FetchDescriptor<DayStatus>(predicate: #Predicate { $0.day == d }))) ?? []
        if let s = all.first { s.isComplete = complete } else { context.insert(DayStatus(day: d, isComplete: complete)) }
        try? context.save()
    }

    /// Saves a recipe as a loggable food: nutrition per 100 g of the finished dish, one serving = cooked weight / servings.
    @discardableResult
    public static func saveRecipe(_ r: Recipe, context: ModelContext) -> FoodItem {
        let all = (try? context.fetch(FetchDescriptor<FoodItem>())) ?? []
        let f = all.first { $0.recipeID == r.id } ?? { let n = FoodItem(name: r.name, source: .recipe, per100g: r.per100g); n.recipeID = r.id; context.insert(n); return n }()
        f.name = r.name; f.per100g = r.per100g; f.servingGrams = r.servingGrams
        f.servingLabel = r.servings > 1 ? "1 of \(Int(r.servings)) servings" : "1 serving"
        f.state = .cooked
        try? context.save()
        return f
    }
}

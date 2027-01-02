#if DEBUG
import Foundation
import SwiftData
import NutritionCore
import NutritionModels

/// Simulator-only: launch with `-seedDemoWeights` (and `-seedDemoFood`) to fill an EMPTY store with ~4 months of realistic weigh-ins
/// (true 1.2 lb/wk loss, noise, one water spike, a 5-day gap, doubled-up days, a goal, and body-fat / lean-mass
/// samples) so charts can be checked visually. Compiled out of release builds.
enum DemoSeed {
    @MainActor static func runIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemoWeights"),
              ((try? context.fetchCount(FetchDescriptor<WeightEntry>())) ?? 1) == 0 else { return }
        var rng = SystemRandomNumberGenerator()
        let cal = Calendar.current
        let n = 120
        for i in 0..<n {
            let ago = n - 1 - i
            if (30...34).contains(ago) { continue }                                    // 5-day gap
            if ago < (UserDefaults.standard.string(forKey: "staleDays").flatMap(Int.init) ?? 0) { continue }   // -staleDays N: no recent weigh-ins
            let day = cal.startOfDay(for: cal.date(byAdding: .day, value: -ago, to: .now)!)
            let lb = 196 - 1.2 * Double(i) / 7 + Double.random(in: -1.2...1.2, using: &rng) + (ago == 18 ? 4.2 : 0)   // a 1.2 lb/wk cut, with a spike
            context.insert(WeightEntry(date: day.addingTimeInterval(7 * 3600 + 600), kg: lb * 0.45359237, source: i % 11 == 3 ? "manual" : "healthkit", sourceName: i % 11 == 3 ? "" : "Withings"))
            if i % 9 == 4 { context.insert(WeightEntry(date: day.addingTimeInterval(21 * 3600), kg: (lb + 1.8) * 0.45359237)) }  // evening
            if i % 7 == 0 {
                let f = 22.0 - 2.5 * Double(i) / Double(n) + Double.random(in: -0.5...0.5, using: &rng)
                context.insert(BodyMetricEntry(kind: .bodyFat, date: day.addingTimeInterval(7 * 3600 + 700), value: f, healthKitUUID: UUID(), sourceName: "Withings"))
                context.insert(BodyMetricEntry(kind: .leanMass, date: day.addingTimeInterval(7 * 3600 + 700),
                                               value: (lb * (1 - f / 100)) * 0.45359237, healthKitUUID: UUID(), sourceName: "Withings"))
            }
        }
        context.insert(Goal(kind: .lose, startKg: 196 * 0.45359237, goalKg: 168 * 0.45359237, rateKgPerWeek: 0))
        try? context.save()
    }
}

extension DemoSeed {
    /// `-seedDemoFood`: today's log, a few library foods and targets, matching the design mockups.
    @MainActor static func seedFoodIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemoFood"),
              ((try? context.fetchCount(FetchDescriptor<FoodItem>())) ?? 1) == 0 else { return }
        func food(_ name: String, _ src: FoodSource, kcal: Double, p: Double, c: Double, f: Double, serving: Double = 100, label: String = "100 g",
                  state: FoodState = .none, yield: Double = 0, fav: Bool = false) -> FoodItem {
            let x = FoodItem(name: name, source: src, per100g: Nutrition(kcal: kcal, protein: p, carbs: c, fat: f), servingGrams: serving, servingLabel: label, state: state)
            x.cookedYield = yield; x.isFavorite = fav; context.insert(x); return x
        }
        let shake = food("Premier Protein Shake", .off, kcal: 49.2, p: 9.2, c: 1.2, f: 0.9, serving: 325, label: "1 bottle", fav: true)
        let chicken = food("Chicken Breast, raw", .usda, kcal: 120, p: 22.5, c: 0, f: 2.6, state: .raw, yield: 0.75)
        chicken.micros = [Nutrient.sodium.rawValue: 65.8, Nutrient.saturatedFat.rawValue: 0.349, Nutrient.cholesterol.rawValue: 72.7, Nutrient.potassium.rawValue: 370, Nutrient.iron.rawValue: 0.4, Nutrient.zinc.rawValue: 0.7, Nutrient.vitaminB6.rawValue: 0.6, Nutrient.vitaminB12.rawValue: 0.3, Nutrient.niacin.rawValue: 10.3, Nutrient.fiber.rawValue: 0, Nutrient.sugar.rawValue: 0]
        let rice = food("Jasmine Rice, cooked", .usda, kcal: 130, p: 2.7, c: 28, f: 0.3, state: .cooked, yield: 0)
        let jim = food("Slim Jim Giant", .off, kcal: 400, p: 16, c: 3, f: 35, serving: 37.5, label: "1 stick")
        let bar = food("Gatorade Protein Bar", .off, kcal: 483, p: 33, c: 47, f: 15, serving: 60, label: "1 bar")
        _ = food("Smash Burger", .custom, kcal: 230, p: 14.7, c: 15, f: 12, serving: 300, label: "1 burger", fav: true)
        _ = food("Chicken Burrito Bowl", .custom, kcal: 190, p: 14, c: 12, f: 9, serving: 200, label: "1 bowl")
        let prep = food("Chicken + Rice Prep", .recipe, kcal: 138, p: 14.3, c: 13.8, f: 2.1, serving: 470, label: "1 of 5 servings", state: .cooked)
        prep.recipeID = UUID()
        for (f, g, u, a, meal, st) in [(shake, 325.0, PortionUnit.servings, 1.0, Meal.breakfast, 0), (chicken, 226.8, .ounces, 8, .lunch, 1), (rice, 300, .grams, 300, .lunch, 2),
                                       (jim, 37.5, .servings, 1, .snacks, 3), (bar, 60, .servings, 1, .snacks, 4)] as [(FoodItem, Double, PortionUnit, Double, Meal, Int)] {
            FoodRepository.log(food: f, grams: g, servings: u == .servings ? a : nil, prep: f.canSwitchPrep ? .raw : .none, unit: u, amount: a, meal: meal,
                               day: .now, context: context)
            _ = st
        }
        FoodRepository.quickAdd(Nutrition(kcal: 220, protein: 13, carbs: 19, fat: 6), meal: .snacks, context: context)
        context.insert(DailyTarget(effectiveFrom: Calendar.current.date(byAdding: .day, value: -30, to: .now)!, kcal: 2350, protein: 185, carbs: 245, fat: 70))
        try? context.save()
    }
}

extension DemoSeed {
    /// `-seedDemoExpenditure`: 100 days of food logged to match the seeded weights' 1.2 lb/wk cut (true expenditure ~2,900), with ~10% of days
    /// unmarked, a binge day, a 3-day travel gap, a zero day marked complete by mistake, and ~30 imported-from-Health days; plus a profile.
    @MainActor static func seedExpenditureIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemoExpenditure"),
              ((try? context.fetchCount(FetchDescriptor<DayStatus>())) ?? 1) == 0 else { return }
        var rng = SystemRandomNumberGenerator()
        let cal = Calendar.current
        let d = SharedStore.defaults
        d.set("male", forKey: SettingsKey.profileSex)
        d.set(cal.date(byAdding: .year, value: -30, to: .now)!.timeIntervalSince1970, forKey: SettingsKey.profileBirth)
        d.set(180.0, forKey: SettingsKey.profileHeightCm)
        d.set(ActivityLevel.moderate.rawValue, forKey: SettingsKey.profileActivity)
        for ago in 1..<100 {
            if (14...16).contains(ago) { continue }                                          // travel: nothing logged
            let day = cal.startOfDay(for: cal.date(byAdding: .day, value: -ago, to: .now)!)
            var kcal = 2250 + Double.random(in: -250...250, using: &rng)
            if ago == 40 { kcal = 4300 }                                                     // a binge day
            let imported = ago > 55 && ago % 3 != 0
            let parts = [0.25, 0.35, 0.3, 0.1]
            for (n, share) in parts.enumerated() {
                let e = LogEntry(food: nil, grams: 0, meal: Meal.allCases[n], timestamp: day.addingTimeInterval(Double(8 + n * 4) * 3600))
                e.quickAdd = Nutrition(kcal: kcal * share, protein: kcal * share * 0.08, carbs: kcal * share * 0.1, fat: kcal * share * 0.035)
                if imported { e.healthKey = "demo|\(day.timeIntervalSince1970)|\(n)"; e.sourceName = "MyFitnessPal"; e.title = "Imported food \(n + 1)" }
                context.insert(e)
            }
            if !imported && ago % 10 != 7 { context.insert(DayStatus(day: day, isComplete: true)) }
        }
        context.insert(DayStatus(day: cal.startOfDay(for: cal.date(byAdding: .day, value: -22, to: .now)!), isComplete: true))   // marked complete, nothing logged
        try? context.save()
    }
}

extension DemoSeed {
    /// `-seedDemoStrategy`: a lose-1-lb/wk goal, a 2,500 kcal target set a week ago, a cut → maintain → lean bulk plan, and
    /// `-aggressiveDay N` for a typed 1,400 kcal target started N days ago (aggressive mode).
    @MainActor static func seedStrategyIfRequested(_ context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-seedDemoStrategy") else { return }
        let cal = Calendar.current
        StrategyStore.onboardingDone = true
        let goals = (try? context.fetch(FetchDescriptor<Goal>())) ?? []
        if let g = goals.first { g.kind = .lose; g.rateKgPerWeek = -0.45359237; g.goalKg = 168 * 0.45359237; g.isActive = true }
        let old = (try? context.fetch(FetchDescriptor<DailyTarget>())) ?? []
        old.forEach { context.delete($0) }
        var kcal = 2500.0, source = "plan"
        if let n = UserDefaults.standard.string(forKey: "aggressiveDay").flatMap(Int.init) {
            kcal = 1400; source = "manual"
            StrategyStore.aggressiveStart = cal.date(byAdding: .day, value: -(n - 1), to: cal.startOfDay(for: .now))
        }
        let t = DailyTarget(effectiveFrom: cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: .now))!, kcal: kcal, protein: 175, carbs: kcal == 2500 ? 300 : 80, fat: kcal == 2500 ? 64 : 40)
        t.source = source
        context.insert(t)
        let start = cal.date(byAdding: .day, value: -28, to: cal.startOfDay(for: .now))!
        StrategyStore.phases = [
            DietPhase(kind: .cut, start: start, weeks: 12, goalKg: 168 * 0.45359237),
            DietPhase(kind: .maintain, start: cal.date(byAdding: .day, value: 84, to: start)!, weeks: 4),
            DietPhase(kind: .leanBulk, start: cal.date(byAdding: .day, value: 112, to: start)!, weeks: 12, goalKg: 182 * 0.45359237),
        ]
        SharedStore.defaults.set(StrategyStore.phases[0].id.uuidString, forKey: SettingsKey.lastPhaseApplied)    // the seeded target stands for the current phase
        try? context.save()
    }
}

/// Simulator-only launch flags for screenshots:
/// `-startTab progress`, `-openSettings YES`, `-openAddWeight YES`, `-startRange 3M`, `-selectDaysAgo 12`,
/// `-scrollTo changes|body|end`, `-goalLb 200 -goalKind gain`, `-staleDays 6` (seed without the last N days), `-chartOpts raw,avg,weekly` (applies chart toggles), `-dailyPick average`.
enum DebugLaunch {
    static var tab: AppTab? {
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "foodLog", "food": .food
        case "strategy", "plan": .plan
        case "knowledge": .knowledge
        case "progress": .summary
        default: nil
        }
    }
    static func flag(_ k: String) -> Bool { UserDefaults.standard.bool(forKey: k) }
    static var range: WeightRange? { UserDefaults.standard.string(forKey: "startRange").flatMap { r in WeightRange.allCases.first { $0.rawValue == r } } }
    /// `-openDetail bodyFat|leanMass|weightData|bodyFatData`
    static var detail: String? { UserDefaults.standard.string(forKey: "openDetail") }
    /// `-openSheet detail|describe|quick|recipe|barcode|label|newFood`, `-searchQuery chicken`, `-describeText "…"`
    static var sheet: String? { UserDefaults.standard.string(forKey: "openSheet") }
    static var searchQuery: String? { UserDefaults.standard.string(forKey: "searchQuery") }
    static var describeText: String? { UserDefaults.standard.string(forKey: "describeText") }
    /// `-openRoute weight|bodyFat|leanMass|...`: push a Summary detail page
    static var route: SummaryRoute? { UserDefaults.standard.string(forKey: "openRoute").flatMap { SummaryRoute.debugNamed($0) } }
    /// `-openAddFood YES` presents the Add Food sheet at launch
    static var scrollTo: String? { UserDefaults.standard.string(forKey: "scrollTo") }
    static var selectDaysAgo: Int? { UserDefaults.standard.string(forKey: "selectDaysAgo").flatMap(Int.init) }

    /// `-goalLb 200 -goalKind gain`, `-staleDays 6` (seed without the last N days) replaces the active goal (for the near / far-off goal screenshots).
    @MainActor static func applyGoal(_ context: ModelContext) {
        guard let lb = UserDefaults.standard.string(forKey: "goalLb").flatMap(Double.init) else { return }
        let kind = GoalKind(rawValue: UserDefaults.standard.string(forKey: "goalKind") ?? "lose") ?? .lose
        let goals = (try? context.fetch(FetchDescriptor<Goal>())) ?? []
        if let g = goals.first { g.goalKg = lb * 0.45359237; g.kind = kind; g.isActive = true }
        else { context.insert(Goal(kind: kind, startKg: lb * 0.45359237, goalKg: lb * 0.45359237, rateKgPerWeek: 0)) }
        try? context.save()
    }

    @MainActor static func applyPrefs() {
        let d = SharedStore.defaults
        if let opts = UserDefaults.standard.string(forKey: "chartOpts") {
            let set = Set(opts.split(separator: ",").map(String.init))
            d.set(set.contains("raw"), forKey: SettingsKey.showRaw)
            d.set(set.contains("avg"), forKey: SettingsKey.show7Day)
            d.set(set.contains("weekly"), forKey: SettingsKey.showWeekly)
        }
        if let p = UserDefaults.standard.string(forKey: "dailyPick") { d.set(p, forKey: SettingsKey.dailyPick) }
    }
}

extension SummaryRoute {
    static func debugNamed(_ n: String) -> SummaryRoute? { allDebug[n] }
    private static var allDebug: [String: SummaryRoute] { ["weight": .weight, "calories": .calories, "macros": .macros, "protein": .protein, "carbs": .carbs, "fat": .fat, "energy": .energy, "activity": .activity, "bodyFat": .bodyFat, "leanMass": .leanMass, "expenditure": .energy, "expenditureDebug": .expenditureDebug, "ringsPreview": .ringsPreview, "nutrients": .nutrients, "electrolytes": .electrolytes, "keyMinerals": .keyMinerals, "vitamins": .vitamins] }
}
#endif

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

// MARK: theme (system colours; carbs are yellow, not orange)

extension Color {
    /// System yellow (#FFD60A in dark mode).
    static let carbs = Color.yellow
    static let protein = Color.blue
    static let fat = Color(red: 1.0, green: 0.40, blue: 0.24)        // red-orange
    /// Calories past the target: the second lap and the "over" number turn amber.
    static let caloriesOver = Color(red: 1.0, green: 0.62, blue: 0.08)         // amber warning tint
    static let calories = Color.green
    /// Cards use the system secondary grouped background (#1C1C1E in dark mode, white in light).
    static let card = Color(.secondarySystemGroupedBackground)
    /// Screen background: the system grouped background (true black in dark mode).
    static let page = Color(.systemGroupedBackground)
    /// Fill for prominent buttons that carry a white label: system green (#30D158) is too light for white text, this is the same hue, deeper.
    static let actionGreen = Color(red: 0.13, green: 0.60, blue: 0.28)
    static let actionOrange = Color(red: 0.80, green: 0.40, blue: 0.02)
}

enum Macro: CaseIterable {
    case calories, protein, carbs, fat
    var color: Color { switch self { case .calories: .calories; case .protein: .protein; case .carbs: .carbs; case .fat: .fat } }
}

/// decimalPad has no Return key: forms get a "Done" button above the keyboard, and scrolling dismisses it.
struct KeyboardDone: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
    }
}

extension View {
    func keyboardDone() -> some View { modifier(KeyboardDone()) }

    /// Digits roll to their new value (instead of the whole text cross-fading) when `value` changes.
    func rolling<V: Equatable>(_ value: V) -> some View {
        contentTransition(.numericText()).animation(.snappy, value: value)
    }

    /// The ONE prominent button in the app's toolbars: Food's "Log +", the screen whose job is logging. Every other toolbar button, "+" included, is neutral glass (`.tint(.primary)`), so toolbars group and read the same on every screen.
    func primaryToolbarAction() -> some View { buttonStyle(.glassProminent).tint(.green) }

    /// The rounded card used all over the food screens.
    func foodCard(padding: CGFloat = 16, fillHeight: Bool = false) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background(Color.card, in: .rect(cornerRadius: 20))
    }
}

enum NumFmt {
    static func int(_ v: Double) -> String { Int(v.rounded()).formatted(.number.grouping(.never)) }
    static func grouped(_ v: Double) -> String { Int(v.rounded()).formatted() }
    static func g(_ v: Double) -> String { "\(int(v))g" }
    static func amount(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) }
    static func macros(_ n: Nutrition) -> String { "\(int(n.protein))P \(int(n.carbs))C \(int(n.fat))F" }
}

extension FoodSource {
    var label: String { switch self { case .off: "Open Food Facts"; case .usda: "USDA"; case .custom: "Custom"; case .recipe: "Recipe" } }
    var longLabel: String { switch self { case .usda: "USDA FoodData Central"; default: label } }
}

extension Meal {
    var name: String { MealNames.name(self) }
}

/// Meal names can be renamed in Settings.
enum MealNames {
    static func name(_ m: Meal) -> String {
        custom()[m.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? defaultName(m)
    }
    static func defaultName(_ m: Meal) -> String { m == .snacks ? "Snacks" : m.rawValue.capitalized }
    static func set(_ name: String, for m: Meal) {
        var c = custom(); c[m.rawValue] = name.trimmingCharacters(in: .whitespaces)
        if let d = try? JSONEncoder().encode(c) { SharedStore.defaults.set(String(decoding: d, as: UTF8.self), forKey: SettingsKey.mealNames) }
    }
    private static func custom() -> [String: String] {
        guard let s = SharedStore.defaults.string(forKey: SettingsKey.mealNames), let d = s.data(using: .utf8) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
    }
}

extension Collection where Element == DailyTarget {
    /// The target in force on `day` (the latest one that started on or before it).
    /// With the calorie schedule applied (higher on training days, same weekly total) and never below 900.
    func current(on day: Date) -> DailyTarget? {
        guard let t = baseTarget(on: day) else { return nil }
        return t.scheduled(on: day)
    }
}

extension DailyTarget {
    /// This target as it applies on `day`: floored at 900, and shifted by the calorie schedule (the difference goes to carbs).
    /// A target below the coach floor (aggressive mode) is never scheduled.
    func scheduled(on day: Date) -> DailyTarget {
        let base = max(StrategyLimits.absoluteMinKcal, kcal)
        let schedule = StrategyStore.schedule, floor = StrategyStore.coachFloor
        var adjusted = base
        if schedule.kind == .training, base >= floor { adjusted = schedule.kcal(base: base, weekday: Calendar.current.component(.weekday, from: day), floor: floor) }
        if adjusted == kcal { return self }
        let t = DailyTarget(effectiveFrom: effectiveFrom, kcal: adjusted, protein: protein, carbs: max(0, carbs + (adjusted - base) / 4), fat: fat)
        t.source = source
        return t
    }
}

extension Collection where Element == LogEntry {
    var totals: Nutrition { reduce(Nutrition()) { $0 + $1.nutrition } }
}

extension LogEntry {
    /// "8 oz", "300 g", "1.5 servings"; Quick Add has no amount.
    var amountText: String? {
        guard food != nil else { return nil }
        switch unit {
        case .grams: return "\(NumFmt.amount(amount > 0 ? amount : grams)) g"
        case .ounces: return "\(NumFmt.amount(amount)) oz"
        case .servings:
            // in the food's own words: "2 slices", "10 crackers", "1/2 cup", "6 oz"; plain "servings" when it has none
            guard let food, food.servingGrams > 0 else { return "\(NumFmt.amount(amount)) \(amount == 1 ? "serving" : "servings")" }
            return Serving(label: food.servingLabel, grams: food.servingGrams).amountText(grams / food.servingGrams)
        }
    }
    var detailText: String { [isImported ? "Imported · \(sourceName)" : nil, amountText, nutrition.protein >= 1 ? "\(NumFmt.int(nutrition.protein)) g protein" : nil].compactMap { $0 }.joined(separator: " · ") }
}

// MARK: navigation state shared by the tabs

@MainActor @Observable final class AppRouter {
    var tab: AppTab = .summary
    /// The day Food Log is showing; Search adds to it.
    var logDay = Calendar.current.startOfDay(for: .now)
    var addMeal = FoodRepository.defaultMeal()
    /// Foods added in this Search visit (shown as "N selected · Done").
    var addedCount = 0
    /// Add Food is a sheet opened from the + buttons on Food Log and Summary.
    var showAddFood = false

    func presentAdd(meal: Meal? = nil) {
        addMeal = meal ?? FoodRepository.defaultMeal()
        addedCount = 0
        showAddFood = true
    }
}

// MARK: search

@MainActor @Observable final class FoodSearchModel {
    var query = ""
    var remote: [FoodCandidate] = []
    var errors: [String] = []
    var loading = false

    /// An amount typed in front of the food: "2 eggs", "6 oz chicken breast".
    var quantity: QuantityQuery? { QuantityQuery.parse(query) }
    /// What to search for (the query without its amount).
    var foodQuery: String { quantity?.query ?? query.trimmingCharacters(in: .whitespaces) }
    /// The typed amount against this food's serving; nil when there is none or it can't apply (a cup of something with no cup weight).
    func applied(_ c: FoodCandidate) -> AppliedQuantity? { quantity.flatMap { ServingResolver.apply($0, to: c.resolvedServing) } }

    /// Debounced by the caller (`.task(id: query)`); cached for 10 minutes per query in the service.
    func fetch() async {
        let q = foodQuery
        guard q.count >= 2 else { remote = []; errors = []; loading = false; return }
        loading = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let r = await FoodSearchService.shared.search(q, usdaKey: SharedStore.defaults.string(forKey: SettingsKey.usdaKey) ?? "")
        guard !Task.isCancelled else { return }
        remote = r.candidates; errors = r.errors; loading = false
    }

    func results(local: [FoodCandidate]) -> [FoodCandidate] {
        FoodSearch.merge(local: local, remote: remote, query: foodQuery)
    }
}

struct FoodRowText {
    /// "Keystone · 2 oz · USDA": brand (normal casing), the portion the + button logs, and where the data came from.
    static func subtitle(_ c: FoodCandidate, portion: Portion?, applied: AppliedQuantity? = nil) -> String {
        let p = applied.map { Portion($0.unit, $0.amount) } ?? portion ?? c.defaultPortion
        let serving = applied?.serving ?? c.serving
        let amount: String
        switch p.unit {
        case .grams: amount = portion == nil && applied == nil ? "per 100 g" : "\(NumFmt.amount(p.amount)) g"       // no serving from the source: say so
        case .ounces: amount = "\(NumFmt.amount(p.amount)) oz"
        case .servings: amount = p.amount == 1 ? serving.label : "\(serving.amountText(p.amount)) (\(NumFmt.int(p.amount * serving.grams)) g)"
        }
        let brand = c.brand.isEmpty ? [] : [c.brand.capitalized]
        let source = (c.source == .custom || c.source == .recipe) ? [c.source.label] : []          // database foods all come from a database; only mine are worth naming
        return (brand + [amount] + source).joined(separator: " · ")
    }

    /// The calories for that same portion, shown in a trailing column.
    static func kcal(_ c: FoodCandidate, portion: Portion?, applied: AppliedQuantity? = nil) -> String {
        let grams = applied?.grams ?? (portion ?? c.defaultPortion).grams(servingGrams: c.servingGrams)
        return "\(NumFmt.grouped(c.per100g.forGrams(grams).kcal)) kcal"
    }

    /// A readable version of a lookup failure, never a raw HTTP code.
    static func friendly(_ errors: [String]) -> String {
        errors.isEmpty ? "" : "Can't reach the online food databases. Showing what's on this iPhone and the results that loaded."
    }
}

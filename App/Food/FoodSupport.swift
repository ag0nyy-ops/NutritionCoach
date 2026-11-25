import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

// MARK: theme (system colours; carbs are yellow, not orange)

extension Color {
    /// Yellow. System yellow (#FFD60A) in dark mode; on a light page it is a deeper golden yellow, because the system one is 1.6:1 against white
    /// and the carbs numbers are text.
    static let carbs = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemYellow : UIColor(red: 0.69, green: 0.52, blue: 0.0, alpha: 1) })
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

// MARK: pushed or presented

private struct EmbeddedInStackKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True for a screen that is pushed inside another NavigationStack (the Add Food sheet pushes its screens instead of stacking sheets).
    var embeddedInStack: Bool { get { self[EmbeddedInStackKey.self] } set { self[EmbeddedInStackKey.self] = newValue } }
}
extension View {
    /// Marks a navigation destination: its content must not open a NavigationStack of its own, and drops its Close button (the back button does that).
    func pushedInStack() -> some View { environment(\.embeddedInStack, true) }
    /// A sheet opened from a pushed screen starts over: it needs its own stack.
    func startsOwnStack() -> some View { environment(\.embeddedInStack, false) }
}

// MARK: sheets and large text

extension View {
    /// The one rule for a short form in a sheet (add a weight, quick add, a phase): it opens at medium, grows to large, and shows the grabber.
    func shortSheet() -> some View { presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
    /// A sheet that is a whole screen of its own (Add Food, settings, setup, a food's page): full height, with the grabber.
    func tallSheet() -> some View { presentationDragIndicator(.visible) }
    /// One line for a name in a list, but the whole name once the text is at an accessibility size (it was cut to "Chicken Bre…").
    func oneLineUnlessLargeText() -> some View { modifier(OneLineUnlessLargeText()) }
}
private struct OneLineUnlessLargeText: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View { content.lineLimit(size.isAccessibilitySize ? nil : 1) }
}

/// A screen's NavigationStack when it is presented on its own, nothing when it is already pushed inside one.
struct StackIfNeeded<Content: View>: View {
    @Environment(\.embeddedInStack) private var embedded
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View { if embedded { content } else { NavigationStack { content } } }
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
    func primaryToolbarAction() -> some View { buttonStyle(.glassProminent).tint(.actionGreen) }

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
    var label: String { switch self { case .off: "Open Food Facts"; case .usda: "USDA"; case .custom: "Custom"; case .recipe: "Recipe"; case .restaurant: "Restaurant" } }
    var longLabel: String { switch self { case .usda: "USDA FoodData Central"; case .restaurant: "MenuStat 2018"; default: label } }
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

    /// When `logDay` was last used (a log, a day picked, the app left). With `MealPlatesDayRule` this puts logging back on today after
    /// 30 idle minutes or a new calendar day, so a log left on yesterday never adds to yesterday.
    var logDayLastActive: Date?

    /// The day to log into right now: today when the log has gone stale, else the day picked. Counts as use.
    @discardableResult
    func freshLogDay(now: Date = .now, calendar: Calendar = .current) -> Date {
        let d = MealPlatesDayRule().day(showing: logDay, lastActive: logDayLastActive, now: now, calendar: calendar)
        if d != logDay { logDay = d }
        logDayLastActive = now
        return d
    }

    /// Marks the log as used (a day picked on purpose, the app or the food page left).
    func touchLogDay(_ now: Date = .now) { logDayLastActive = now }

    /// Picks a day on purpose (a past meal from Search, a day stepper).
    func pickLogDay(_ day: Date, calendar: Calendar = .current) {
        logDay = calendar.startOfDay(for: day)
        touchLogDay()
    }

    func presentAdd(meal: Meal? = nil) {
        freshLogDay()                                    // Summary's + and every Add Food sheet log into today unless a day was picked just now
        addMeal = meal ?? FoodRepository.defaultMeal()
        addedCount = 0
        showAddFood = true
    }
}

// MARK: search

@MainActor @Observable final class FoodSearchModel {
    var query = ""
    /// The latest answer: local results first, then updated as each network source lands.
    private(set) var results: SearchResults?
    /// The foods behind the shown hits, grouped (Yours, Restaurants, Foods, Packaged) and flat.
    private(set) var groups: [(group: ResultGroup, foods: [FoodCandidate])] = []
    private(set) var foods: [FoodCandidate] = []
    var loading = false
    /// True when no network source could be reached: results are only what is on this iPhone.
    var offline: Bool { results?.network == .offline }
    var errors: [String] { offline ? ["offline"] : [] }

    /// An amount typed in front of the food: "2 eggs", "6 oz chicken breast".
    var quantity: QuantityQuery? { QuantityQuery.parse(query) }
    /// The typed amount against this food's serving; nil when there is none or it can't apply (a cup of something with no cup weight).
    func applied(_ c: FoodCandidate) -> AppliedQuantity? {
        // a menu item with no published weight is counted, never weighed: "6 oz big mac" must not become 1.7 Big Macs
        quantity.flatMap { ServingResolver.apply($0, to: c.resolvedServing) }.flatMap { c.isWeightless && $0.unit != .servings ? nil : $0 }
    }
    /// A barcode typed or pasted into the search.
    var barcodeHit: FoodCandidate? { results?.barcodeHit }

    /// Run from `.task(id: query)`: a new keystroke cancels this one (and its network requests). The engine debounces the network by 250 ms.
    func fetch(library: [FoodCandidate] = [], perGroup: Int = 12) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { results = nil; groups = []; foods = []; loading = false; return }
        loading = true
        let engine = await FoodSearchHub.shared.engine
        for await r in engine.results(for: q, library: library, remote: FoodSearchHub.remoteSources) {
            // also dropped when the text has moved on: "Try Again" runs outside the .task(id:) that cancels stale work
            guard !Task.isCancelled, q == query.trimmingCharacters(in: .whitespaces) else { return }
            results = r
            groups = r.groups.map { g in (g.group, g.hits.prefix(perGroup).compactMap(engine.food(for:))) }
            foods = r.ranked.prefix(40).compactMap(engine.food(for:))
            loading = r.network == .loading
        }
        if !Task.isCancelled { loading = false }
    }

    /// The ranked foods, flat (ingredient and match pickers).
    func results(local: [FoodCandidate]) -> [FoodCandidate] { foods }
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
        case .servings: amount = p.amount == 1 ? serving.label : serving.isWeightless ? serving.amountText(p.amount) : "\(serving.amountText(p.amount)) (\(NumFmt.int(p.amount * serving.grams)) g)"
        }
        let brand = c.brand.isEmpty ? [] : [c.brand == c.brand.uppercased() ? c.brand.capitalized : c.brand]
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
        errors.isEmpty ? "" : "Can't reach the food databases. Showing foods saved on this iPhone."
    }
}

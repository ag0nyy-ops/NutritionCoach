import AppIntents
import SwiftData
import NutritionCore
import NutritionModels

// Shortcuts and Siri actions that work without opening the app. They run in the app's process (in the background), use the same
// database as the windows (`AppData`), and refresh the widgets after anything they log.

// MARK: shared helpers

@MainActor enum IntentData {
    static func context() throws -> ModelContext {
        switch AppData.container {
        case .success(let c): return c.mainContext
        case .failure(let e): throw e
        }
    }

    /// What's been eaten today and the target in force today (with the training-day schedule applied, like the rings).
    static func today(_ context: ModelContext) -> (eaten: Nutrition, target: DailyTarget?) {
        let day = Calendar.current.startOfDay(for: .now)
        let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == day }))) ?? []
        let targets = (try? context.fetch(FetchDescriptor<DailyTarget>(sortBy: [SortDescriptor(\.effectiveFrom)]))) ?? []
        return (entries.totals, targets.current(on: day))
    }

    /// "1,320 kcal left today. Protein 95 g, carbs 140 g and fat 30 g to go." Short enough for Siri to read out.
    static func remainingSentence(_ context: ModelContext) -> String {
        let (eaten, target) = today(context)
        guard let t = target else {
            return "You've eaten \(NumFmt.grouped(eaten.kcal)) kcal today. Set up your plan in Nutrition to get a target."
        }
        let left = t.kcal - eaten.kcal
        let kcal = left < 0 ? "\(NumFmt.grouped(-left)) kcal over today." : "\(NumFmt.grouped(left)) kcal left today."
        let macros = [("Protein", t.protein - eaten.protein), ("carbs", t.carbs - eaten.carbs), ("fat", t.fat - eaten.fat)]
            .filter { $0.1 >= 1 }.map { "\($0.0) \(NumFmt.grouped($0.1)) g" }
        guard !macros.isEmpty else { return kcal + " Every macro target is met." }
        let list = macros.count == 1 ? macros[0] : macros.dropLast().joined(separator: ", ") + " and " + macros.last!
        let capitalised = list.prefix(1).uppercased() + String(list.dropFirst())
        return "\(kcal) \(capitalised) to go."
    }

    /// After a log from outside the app: the widgets and Control Center value show the new numbers.
    static func refreshWidgets(_ context: ModelContext) { WidgetSnapshotWriter.write(context: context) }
}

/// The four meals, for Shortcuts' pickers. Mirrors `Meal` (Settings can rename meals; the picker keeps the standard names).
enum MealOption: String, AppEnum {
    case breakfast, lunch, dinner, snacks
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Meal"
    static let caseDisplayRepresentations: [MealOption: DisplayRepresentation] = [
        .breakfast: "Breakfast", .lunch: "Lunch", .dinner: "Dinner", .snacks: "Snacks",
    ]
    var meal: Meal { Meal(rawValue: rawValue) ?? .snacks }
}

// MARK: quick add

struct QuickAddIntent: AppIntent {
    static let title: LocalizedStringResource = "Quick Add Calories"
    static let description = IntentDescription("Logs calories, and optionally protein, carbs and fat, without opening Nutrition.")

    @Parameter(title: "Calories") var calories: Double
    @Parameter(title: "Protein (g)") var protein: Double?
    @Parameter(title: "Carbs (g)") var carbs: Double?
    @Parameter(title: "Fat (g)") var fat: Double?
    @Parameter(title: "Meal", description: "Leave empty for the meal for this time of day.") var meal: MealOption?

    static var parameterSummary: some ParameterSummary {
        Summary("Quick add \(\.$calories) kcal to \(\.$meal)") { \.$protein; \.$carbs; \.$fat }
    }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard (1...10_000).contains(calories), [protein, carbs, fat].allSatisfy({ ($0 ?? 0) >= 0 && ($0 ?? 0) <= 2_000 }) else {
            return .result(dialog: "Those numbers look off, so nothing was logged.")
        }
        let context = try IntentData.context()
        let n = Nutrition(kcal: calories, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
        let m = meal?.meal ?? FoodRepository.defaultMeal()
        _ = FoodRepository.quickAdd(n, meal: m, context: context)
        IntentData.refreshWidgets(context)
        return .result(dialog: "Logged \(NumFmt.grouped(calories)) kcal to \(m.name). \(IntentData.remainingSentence(context))")
    }
}

// MARK: log a food again

/// A food you've logged before, for "Log Again" in Shortcuts. Suggestions are your favourites, then what you log most recently.
struct FoodEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Food"
    static let defaultQuery = FoodEntityQuery()
    let id: UUID
    let name: String
    let detail: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(detail)") }
}

struct FoodEntityQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [FoodEntity] {
        try await MainActor.run { try FoodLookup.foods(ids: identifiers) }
    }
    func suggestedEntities() async throws -> [FoodEntity] {
        try await MainActor.run { try FoodLookup.suggested() }
    }
    func entities(matching string: String) async throws -> [FoodEntity] {
        try await MainActor.run { try FoodLookup.matching(string) }
    }
}

@MainActor enum FoodLookup {
    private static func entity(_ f: FoodItem) -> FoodEntity {
        let unit = f.lastUnit == .servings && f.lastAmount != 1 ? "servings" : f.lastUnit.label
        let serving = f.lastAmount > 0 ? "last time \(NumFmt.amount(f.lastAmount)) \(unit)" : f.servingLabel
        return FoodEntity(id: f.id, name: f.name, detail: [f.brand.isEmpty ? nil : f.brand, f.isFavorite ? "Favourite" : nil, serving].compactMap { $0 }.joined(separator: " · "))
    }
    /// Foods you've actually logged (a search result you never logged isn't offered).
    private static func logged(_ context: ModelContext) throws -> [FoodItem] {
        try context.fetch(FetchDescriptor<FoodItem>(predicate: #Predicate { $0.useCount > 0 || $0.isFavorite }))
    }
    static func foods(ids: [UUID]) throws -> [FoodEntity] {
        let context = try IntentData.context()
        let all = try context.fetch(FetchDescriptor<FoodItem>(predicate: #Predicate { ids.contains($0.id) }))
        return all.map(entity)
    }
    static func suggested() throws -> [FoodEntity] {
        let foods = try logged(IntentData.context())
        let favourites = foods.filter(\.isFavorite).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let recent = foods.filter { !$0.isFavorite }.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
        return Array((favourites + recent).prefix(30)).map(entity)
    }
    static func matching(_ text: String) throws -> [FoodEntity] {
        let foods = try logged(IntentData.context())
        return foods.filter { $0.name.localizedCaseInsensitiveContains(text) || $0.brand.localizedCaseInsensitiveContains(text) }
            .sorted { $0.useCount > $1.useCount }.prefix(30).map(entity)
    }
    static func item(_ id: UUID, _ context: ModelContext) throws -> FoodItem? {
        try context.fetch(FetchDescriptor<FoodItem>(predicate: #Predicate { $0.id == id })).first
    }
}

struct LogAgainIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Food Again"
    static let description = IntentDescription("Logs a food you've had before, in the amount you logged last time.")

    @Parameter(title: "Food") var food: FoodEntity
    @Parameter(title: "Meal", description: "Leave empty for the meal for this time of day.") var meal: MealOption?

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$food) to \(\.$meal)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try IntentData.context()
        guard let item = try FoodLookup.item(food.id, context) else {
            return .result(dialog: "That food isn't in Nutrition any more.")
        }
        let m = meal?.meal ?? FoodRepository.defaultMeal()
        let entry = FoodRepository.logAgain(item, meal: m, context: context)
        IntentData.refreshWidgets(context)
        return .result(dialog: "Logged \(item.name) (\(NumFmt.grouped(entry.nutrition.kcal)) kcal) to \(m.name). \(IntentData.remainingSentence(context))")
    }
}

// MARK: weight

struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Weight"
    static let description = IntentDescription("Logs a weigh-in in your weight unit, and saves it to Apple Health if Health is connected.")

    @Parameter(title: "Weight", description: "In the unit set in Nutrition (lb or kg).") var weight: Double

    static var parameterSummary: some ParameterSummary { Summary("Log a weight of \(\.$weight)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = try IntentData.context()
        let unit = TrendSettings.unit
        let kg = unit.toKg(weight)
        guard (20...400).contains(kg) else {            // the same range the Log Weight sheet allows
            return .result(dialog: "\(NumFmt.amount(weight)) \(unit.rawValue) looks off, so nothing was logged.")
        }
        let healthOn = SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled)
        await WeightLog.add(kg: kg, context: context, health: healthOn ? HealthWeightStore() : nil)
        await AppRefresh.weightsChanged(context)
        IntentData.refreshWidgets(context)
        return .result(dialog: "Logged \(NumFmt.amount(weight)) \(unit.rawValue).")
    }
}

// MARK: read-only

struct RemainingTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Calories Left Today"
    static let description = IntentDescription("Says how many calories and grams of each macro are left of today's target. The text can be used in other actions.")

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = IntentData.remainingSentence(try IntentData.context())
        return .result(value: text, dialog: "\(text)")
    }
}

// MARK: Siri and the Shortcuts app

/// What shows up in the Shortcuts app and Spotlight without any setup, and the phrases Siri answers to.
struct NutritionShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RemainingTodayIntent(),
                    phrases: ["How many calories do I have left in \(.applicationName)", "What's left today in \(.applicationName)", "\(.applicationName) calories left"],
                    shortTitle: "Calories Left", systemImageName: "flame")
        AppShortcut(intent: QuickAddIntent(),
                    phrases: ["Quick add calories in \(.applicationName)", "Add calories to \(.applicationName)"],
                    shortTitle: "Quick Add", systemImageName: "plus.circle")
        AppShortcut(intent: LogAgainIntent(),
                    phrases: ["Log \(\.$food) in \(.applicationName)", "Log a food again in \(.applicationName)"],
                    shortTitle: "Log Again", systemImageName: "arrow.counterclockwise")
        AppShortcut(intent: OpenAddFoodIntent(),
                    phrases: ["Log food in \(.applicationName)", "Open Add Food in \(.applicationName)"],
                    shortTitle: "Log Food", systemImageName: "fork.knife")
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["Log my weight in \(.applicationName)", "Log weight in \(.applicationName)"],
                    shortTitle: "Log Weight", systemImageName: "scalemass")
    }
}

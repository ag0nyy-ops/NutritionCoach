import Foundation
import SwiftData
import NutritionCore

// A backup is one JSON file with every record in the store plus the preferences worth carrying to a new install. It exists because the
// store lives only on this iPhone (CloudKit is off, see SharedStore): deleting the app, or a schema change that fails to migrate, loses it.
//
// Every record keeps its id, so importing the same file twice adds nothing the second time, and Health links (healthKitUUID, healthKey,
// the entry id written to Health) survive a reinstall. `schemaVersion` is bumped whenever a field changes meaning; reading keeps
// accepting every older version.

public struct NutritionBackup: Codable, Sendable, Equatable {
    public static let formatID = "com.jay.NutritionCoach.backup"
    public static let currentSchemaVersion = 1

    public var format = NutritionBackup.formatID
    public var schemaVersion = NutritionBackup.currentSchemaVersion
    public var exportedAt = Date()
    /// "1.0 (1)", for reading the file later. Not used on import.
    public var appVersion = ""
    /// The time zone the file was made in, so `day` values (local midnights) can be read correctly later.
    public var timeZone = TimeZone.current.identifier

    public var weights: [WeightRecord] = []
    public var bodyMetrics: [BodyMetricRecord] = []
    public var foods: [FoodRecord] = []
    public var logEntries: [LogRecord] = []
    public var recipes: [RecipeRecord] = []
    public var dayStatuses: [DayStatusRecord] = []
    public var targets: [TargetRecord] = []
    public var expenditure: [ExpenditureRecord] = []
    public var goals: [GoalRecord] = []
    public var checkIns: [CheckInRecord] = []
    /// Preferences from the shared UserDefaults, keyed by their `SettingsKey`. Only `BackupSettings.keys` are written or read.
    public var settings: [String: BackupValue] = [:]

    public init() {}

    public var recordCount: Int {
        weights.count + bodyMetrics.count + foods.count + logEntries.count + recipes.count + dayStatuses.count
            + targets.count + expenditure.count + goals.count + checkIns.count
    }
}

// MARK: records (one per @Model, every stored property)

public struct WeightRecord: Codable, Sendable, Equatable {
    public var id: UUID, date: Date, kg: Double, source: String, sourceName: String, healthKitUUID: UUID?
}

public struct BodyMetricRecord: Codable, Sendable, Equatable {
    public var id: UUID, kind: BodyMetric, date: Date, value: Double, healthKitUUID: UUID?, sourceName: String
}

public struct FoodRecord: Codable, Sendable, Equatable {
    public var id: UUID, name: String, brand: String, barcode: String?, externalID: String?
    public var source: FoodSource, state: FoodState, per100g: Nutrition, servingGrams: Double, servingLabel: String
    public var cookedYield: Double, micros: [String: Double]
    public var lastAmount: Double, lastUnit: PortionUnit, lastPrep: FoodState
    public var recipeID: UUID?, isFavorite: Bool, useCount: Int, lastUsed: Date?
}

public struct LogRecord: Codable, Sendable, Equatable {
    public var id: UUID
    /// The FoodItem behind the entry; nil for Quick Add and Health imports.
    public var foodID: UUID?
    public var quickAdd: Nutrition?
    public var grams: Double, servings: Double?, prep: FoodState, unit: PortionUnit, amount: Double
    public var extras: [String: Double], title: String, sourceName: String, healthKey: String?
    public var meal: Meal, timestamp: Date, day: Date
    /// For people reading the file (and the CSV): the name shown in the log and what the entry added up to when exported.
    /// Ignored on import; the app recomputes both from the food.
    public var name: String, total: Nutrition
}

public struct RecipeRecord: Codable, Sendable, Equatable {
    public var id: UUID, name: String, ingredients: [RecipeIngredient], cookedGrams: Double, servings: Double
}

public struct DayStatusRecord: Codable, Sendable, Equatable {
    public var day: Date, isComplete: Bool
}

public struct TargetRecord: Codable, Sendable, Equatable {
    public var id: UUID, effectiveFrom: Date, kcal: Double, protein: Double, carbs: Double, fat: Double, source: String
}

public struct ExpenditureRecord: Codable, Sendable, Equatable {
    public var id: UUID, date: Date, kcal: Double, confidence: Double
}

public struct GoalRecord: Codable, Sendable, Equatable {
    public var id: UUID, kind: GoalKind, startDate: Date, startKg: Double, goalKg: Double, rateKgPerWeek: Double, isActive: Bool
}

public struct CheckInRecord: Codable, Sendable, Equatable {
    public var id: UUID, date: Date
    public var oldExpenditure: Double, newExpenditure: Double, oldKcal: Double, newKcal: Double, trendKg: Double
    public var accepted: Bool?, proposalJSON: String, appliedTargetID: UUID?
    public var oldProtein: Double, oldCarbs: Double, oldFat: Double, oldSource: String
}

// MARK: model <-> record

extension WeightRecord {
    init(_ m: WeightEntry) { self.init(id: m.id, date: m.date, kg: m.kg, source: m.source, sourceName: m.sourceName, healthKitUUID: m.healthKitUUID) }
    func model() -> WeightEntry {
        let m = WeightEntry(date: date, kg: kg, source: source, healthKitUUID: healthKitUUID, sourceName: sourceName)
        m.id = id
        return m
    }
}

extension BodyMetricRecord {
    init(_ m: BodyMetricEntry) { self.init(id: m.id, kind: m.kind, date: m.date, value: m.value, healthKitUUID: m.healthKitUUID, sourceName: m.sourceName) }
    func model() -> BodyMetricEntry {
        let m = BodyMetricEntry(kind: kind, date: date, value: value, healthKitUUID: healthKitUUID, sourceName: sourceName)
        m.id = id
        return m
    }
}

extension FoodRecord {
    init(_ m: FoodItem) {
        self.init(id: m.id, name: m.name, brand: m.brand, barcode: m.barcode, externalID: m.externalID,
                  source: m.source, state: m.state, per100g: m.per100g, servingGrams: m.servingGrams, servingLabel: m.servingLabel,
                  cookedYield: m.cookedYield, micros: m.micros,
                  lastAmount: m.lastAmount, lastUnit: m.lastUnit, lastPrep: m.lastPrep,
                  recipeID: m.recipeID, isFavorite: m.isFavorite, useCount: m.useCount, lastUsed: m.lastUsed)
    }
    func model() -> FoodItem {
        let m = FoodItem(name: name, source: source, per100g: per100g, servingGrams: servingGrams, servingLabel: servingLabel, state: state)
        m.id = id; m.brand = brand; m.barcode = barcode; m.externalID = externalID
        m.cookedYield = cookedYield; m.micros = micros
        m.lastAmount = lastAmount; m.lastUnit = lastUnit; m.lastPrep = lastPrep
        m.recipeID = recipeID; m.isFavorite = isFavorite; m.useCount = useCount; m.lastUsed = lastUsed
        return m
    }
}

extension LogRecord {
    init(_ m: LogEntry) {
        self.init(id: m.id, foodID: m.food?.id, quickAdd: m.quickAdd, grams: m.grams, servings: m.servings, prep: m.prep, unit: m.unit, amount: m.amount,
                  extras: m.extras, title: m.title, sourceName: m.sourceName, healthKey: m.healthKey,
                  meal: m.meal, timestamp: m.timestamp, day: m.day, name: m.displayName, total: m.nutrition)
    }
    func model(food: FoodItem?) -> LogEntry {
        let m = LogEntry(food: food, grams: grams, meal: meal, timestamp: timestamp)
        m.id = id; m.quickAdd = quickAdd; m.servings = servings; m.prep = prep; m.unit = unit; m.amount = amount
        m.extras = extras; m.title = title; m.sourceName = sourceName; m.healthKey = healthKey
        m.day = day                                    // as stored, not recomputed in today's time zone
        return m
    }
}

extension RecipeRecord {
    init(_ m: Recipe) { self.init(id: m.id, name: m.name, ingredients: m.ingredients, cookedGrams: m.cookedGrams, servings: m.servings) }
    func model() -> Recipe {
        let m = Recipe(name: name, ingredients: ingredients, cookedGrams: cookedGrams, servings: servings)
        m.id = id
        return m
    }
}

extension DayStatusRecord {
    init(_ m: DayStatus) { self.init(day: m.day, isComplete: m.isComplete) }
    func model() -> DayStatus { DayStatus(day: day, isComplete: isComplete) }
}

extension TargetRecord {
    init(_ m: DailyTarget) { self.init(id: m.id, effectiveFrom: m.effectiveFrom, kcal: m.kcal, protein: m.protein, carbs: m.carbs, fat: m.fat, source: m.source) }
    func model() -> DailyTarget {
        let m = DailyTarget(effectiveFrom: effectiveFrom, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
        m.id = id; m.source = source
        return m
    }
}

extension ExpenditureRecord {
    init(_ m: ExpenditureEstimate) { self.init(id: m.id, date: m.date, kcal: m.kcal, confidence: m.confidence) }
    func model() -> ExpenditureEstimate {
        let m = ExpenditureEstimate(date: date, kcal: kcal, confidence: confidence)
        m.id = id
        return m
    }
}

extension GoalRecord {
    init(_ m: Goal) { self.init(id: m.id, kind: m.kind, startDate: m.startDate, startKg: m.startKg, goalKg: m.goalKg, rateKgPerWeek: m.rateKgPerWeek, isActive: m.isActive) }
    func model() -> Goal {
        let m = Goal(kind: kind, startKg: startKg, goalKg: goalKg, rateKgPerWeek: rateKgPerWeek, startDate: startDate)
        m.id = id; m.isActive = isActive
        return m
    }
}

extension CheckInRecord {
    init(_ m: CheckIn) {
        self.init(id: m.id, date: m.date, oldExpenditure: m.oldExpenditure, newExpenditure: m.newExpenditure, oldKcal: m.oldKcal, newKcal: m.newKcal,
                  trendKg: m.trendKg, accepted: m.accepted, proposalJSON: m.proposalJSON, appliedTargetID: m.appliedTargetID,
                  oldProtein: m.oldProtein, oldCarbs: m.oldCarbs, oldFat: m.oldFat, oldSource: m.oldSource)
    }
    func model() -> CheckIn {
        let m = CheckIn(date: date, oldExpenditure: oldExpenditure, newExpenditure: newExpenditure, oldKcal: oldKcal, newKcal: newKcal, trendKg: trendKg)
        m.id = id; m.accepted = accepted; m.proposalJSON = proposalJSON; m.appliedTargetID = appliedTargetID
        m.oldProtein = oldProtein; m.oldCarbs = oldCarbs; m.oldFat = oldFat; m.oldSource = oldSource
        return m
    }
}

// MARK: settings

/// A UserDefaults value, tagged with its type so a Double stays a Double and a Bool stays a Bool on the way back.
public enum BackupValue: Codable, Sendable, Equatable {
    case string(String), double(Double), int(Int), bool(Bool)

    private enum CodingKeys: String, CodingKey { case type, value }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "string": self = .string(try c.decode(String.self, forKey: .value))
        case "double": self = .double(try c.decode(Double.self, forKey: .value))
        case "int": self = .int(try c.decode(Int.self, forKey: .value))
        case "bool": self = .bool(try c.decode(Bool.self, forKey: .value))
        case let t: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown setting type \(t)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let v): try c.encode("string", forKey: .type); try c.encode(v, forKey: .value)
        case .double(let v): try c.encode("double", forKey: .type); try c.encode(v, forKey: .value)
        case .int(let v): try c.encode("int", forKey: .type); try c.encode(v, forKey: .value)
        case .bool(let v): try c.encode("bool", forKey: .type); try c.encode(v, forKey: .value)
        }
    }

    /// What UserDefaults hands back: a String or an NSNumber (Bools are CFBoolean). Anything else (Data, arrays) isn't one of ours.
    init?(defaultsObject o: Any) {
        if let s = o as? String { self = .string(s); return }
        guard let n = o as? NSNumber else { return nil }
        if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) }
        else if CFNumberIsFloatType(n as CFNumber) { self = .double(n.doubleValue) }
        else { self = .int(n.intValue) }
    }

    var defaultsObject: Any {
        switch self {
        case .string(let v): return v
        case .double(let v): return v
        case .int(let v): return v
        case .bool(let v): return v
        }
    }
}

public enum BackupSettings {
    /// Preferences worth carrying to a new install: units, trend, profile, plan (macros, schedule, phases) and how the app is laid out.
    /// Left out on purpose: the USDA key (a credential), the Health, Activity and reminder switches (iOS asks for permission again
    /// on a new install, so restoring "on" would lie) and the Health import cursor.
    public static let keys: [String] = [
        SettingsKey.weightUnit, SettingsKey.trendAlpha, SettingsKey.dailyPick, SettingsKey.dampenOutliers,
        SettingsKey.summaryLayout, SettingsKey.dietSetupState, SettingsKey.photoCloud,
        SettingsKey.profileSex, SettingsKey.profileBirth, SettingsKey.profileHeightCm, SettingsKey.profileActivity,
        SettingsKey.strategyMacros, SettingsKey.strategySchedule, SettingsKey.strategyPhases, SettingsKey.checkInWeekday,
        SettingsKey.aggressiveStart, SettingsKey.onboardingDone, SettingsKey.lastTrendKg, SettingsKey.lastPhaseApplied,
        SettingsKey.mealNames, SettingsKey.nutrientTargets, SettingsKey.changeWindow, SettingsKey.showRaw, SettingsKey.show7Day, SettingsKey.showWeekly,
        SettingsKey.reminderMinutes, HealthNutrition.writeKey,
    ]

    static func read(_ d: UserDefaults) -> [String: BackupValue] {
        var out: [String: BackupValue] = [:]
        for k in keys { if let o = d.object(forKey: k), let v = BackupValue(defaultsObject: o) { out[k] = v } }
        return out
    }
}

// MARK: export

extension NutritionBackup {
    /// Everything in the store, oldest first.
    public static func make(from context: ModelContext, appVersion: String = "", defaults: UserDefaults = SharedStore.defaults,
                            now: Date = .now, timeZone: TimeZone = .current) throws -> NutritionBackup {
        var b = NutritionBackup()
        b.exportedAt = now
        b.appVersion = appVersion
        b.timeZone = timeZone.identifier
        b.weights = try context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date)])).map(WeightRecord.init)
        b.bodyMetrics = try context.fetch(FetchDescriptor<BodyMetricEntry>(sortBy: [SortDescriptor(\.date)])).map(BodyMetricRecord.init)
        b.foods = try context.fetch(FetchDescriptor<FoodItem>(sortBy: [SortDescriptor(\.name)])).map(FoodRecord.init)
        b.logEntries = try context.fetch(FetchDescriptor<LogEntry>(sortBy: [SortDescriptor(\.timestamp)])).map(LogRecord.init)
        b.recipes = try context.fetch(FetchDescriptor<Recipe>(sortBy: [SortDescriptor(\.name)])).map(RecipeRecord.init)
        b.dayStatuses = try context.fetch(FetchDescriptor<DayStatus>(sortBy: [SortDescriptor(\.day)])).map(DayStatusRecord.init)
        b.targets = try context.fetch(FetchDescriptor<DailyTarget>(sortBy: [SortDescriptor(\.effectiveFrom)])).map(TargetRecord.init)
        b.expenditure = try context.fetch(FetchDescriptor<ExpenditureEstimate>(sortBy: [SortDescriptor(\.date)])).map(ExpenditureRecord.init)
        b.goals = try context.fetch(FetchDescriptor<Goal>(sortBy: [SortDescriptor(\.startDate)])).map(GoalRecord.init)
        b.checkIns = try context.fetch(FetchDescriptor<CheckIn>(sortBy: [SortDescriptor(\.date)])).map(CheckInRecord.init)
        b.settings = BackupSettings.read(defaults)
        return b
    }

    /// Pretty-printed, keys sorted, dates as ISO 8601 with milliseconds (UTC).
    public func jsonData() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(date.formatted(BackupDates.fractional))
        }
        return try e.encode(self)
    }

    /// Reads a backup file. Checks the header first so a newer file or a stray JSON gives a clear message, not a decoding error.
    public static func decode(_ data: Data) throws -> NutritionBackup {
        struct Header: Decodable { var format: String?; var schemaVersion: Int? }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = try? BackupDates.fractional.parse(s) { return date }
            if let date = try? BackupDates.whole.parse(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not an ISO 8601 date: \(s)")
        }
        guard let h = try? d.decode(Header.self, from: data), h.format == formatID, let v = h.schemaVersion else { throw BackupError.notABackup }
        guard v <= currentSchemaVersion else { throw BackupError.newerVersion(v) }
        do { return try d.decode(NutritionBackup.self, from: data) }
        catch { throw BackupError.damaged(String(describing: error)) }
    }
}

enum BackupDates {
    static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    static let whole = Date.ISO8601FormatStyle()
}

public enum BackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion(Int)
    case damaged(String)

    public var errorDescription: String? {
        switch self {
        case .notABackup: "This file isn't a Nutrition backup."
        case .newerVersion(let v): "This backup was made by a newer version of the app (format \(v)). Update the app, then import it again."
        case .damaged: "This backup couldn't be read. It may be incomplete or edited."
        }
    }
}

// MARK: import

public struct BackupMergeResult: Sendable, Equatable {
    public var logEntries = 0, weights = 0, foods = 0
    /// Body readings, recipes, day flags, targets, expenditure, goals and check-ins.
    public var other = 0
    /// Records already on this iPhone (same id, or the same Health sample), left as they are.
    public var skipped = 0
    public var settings = 0
    public var added: Int { logEntries + weights + foods + other }
}

extension NutritionBackup {
    /// Adds what isn't on this iPhone yet. Never changes or deletes anything already here: a record with the same id (or the same Health
    /// sample, or for foods the same database entry) is skipped, and a setting is restored only if it was never set on this iPhone.
    /// Saves once at the end; if that fails nothing is kept.
    @discardableResult
    public func merge(into context: ModelContext, defaults: UserDefaults = SharedStore.defaults) throws -> BackupMergeResult {
        var r = BackupMergeResult()

        // Foods first, so log entries can link to them. A cached database food (same source and external id) maps onto the one here.
        let foodsHere = try context.fetch(FetchDescriptor<FoodItem>())
        var foodByID = Dictionary(foodsHere.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var foodByExternal = Dictionary(foodsHere.compactMap { f in f.externalID.map { ("\(f.source.rawValue)|\($0)", f) } }, uniquingKeysWith: { a, _ in a })
        for rec in foods {
            if foodByID[rec.id] != nil { r.skipped += 1; continue }
            let ext = rec.externalID.map { "\(rec.source.rawValue)|\($0)" }
            if let ext, let same = foodByExternal[ext] { foodByID[rec.id] = same; r.skipped += 1; continue }
            let f = rec.model()
            context.insert(f)
            foodByID[rec.id] = f
            if let ext { foodByExternal[ext] = f }
            r.foods += 1
        }

        let logsHere = try context.fetch(FetchDescriptor<LogEntry>())
        var logIDs = Set(logsHere.map(\.id)), healthKeys = Set(logsHere.compactMap(\.healthKey))
        for rec in logEntries {
            if logIDs.contains(rec.id) || rec.healthKey.map({ healthKeys.contains($0) }) == true { r.skipped += 1; continue }
            context.insert(rec.model(food: rec.foodID.flatMap { foodByID[$0] }))
            logIDs.insert(rec.id)
            if let k = rec.healthKey { healthKeys.insert(k) }
            r.logEntries += 1
        }

        let weightsHere = try context.fetch(FetchDescriptor<WeightEntry>())
        var weightIDs = Set(weightsHere.map(\.id)), weightSamples = Set(weightsHere.compactMap(\.healthKitUUID))
        for rec in weights {
            if weightIDs.contains(rec.id) || rec.healthKitUUID.map({ weightSamples.contains($0) }) == true { r.skipped += 1; continue }
            context.insert(rec.model())
            weightIDs.insert(rec.id)
            if let u = rec.healthKitUUID { weightSamples.insert(u) }
            r.weights += 1
        }

        let bodyHere = try context.fetch(FetchDescriptor<BodyMetricEntry>())
        var bodyIDs = Set(bodyHere.map(\.id)), bodySamples = Set(bodyHere.compactMap(\.healthKitUUID))
        for rec in bodyMetrics {
            if bodyIDs.contains(rec.id) || rec.healthKitUUID.map({ bodySamples.contains($0) }) == true { r.skipped += 1; continue }
            context.insert(rec.model())
            bodyIDs.insert(rec.id)
            if let u = rec.healthKitUUID { bodySamples.insert(u) }
            r.other += 1
        }

        var recipeIDs = Set(try context.fetch(FetchDescriptor<Recipe>()).map(\.id))
        for rec in recipes {
            if !recipeIDs.insert(rec.id).inserted { r.skipped += 1; continue }
            context.insert(rec.model()); r.other += 1
        }

        var days = Set(try context.fetch(FetchDescriptor<DayStatus>()).map(\.day))
        for rec in dayStatuses {
            if !days.insert(rec.day).inserted { r.skipped += 1; continue }
            context.insert(rec.model()); r.other += 1
        }

        var targetIDs = Set(try context.fetch(FetchDescriptor<DailyTarget>()).map(\.id))
        for rec in targets {
            if !targetIDs.insert(rec.id).inserted { r.skipped += 1; continue }
            context.insert(rec.model()); r.other += 1
        }

        var estimateIDs = Set(try context.fetch(FetchDescriptor<ExpenditureEstimate>()).map(\.id))
        for rec in expenditure {
            if !estimateIDs.insert(rec.id).inserted { r.skipped += 1; continue }
            context.insert(rec.model()); r.other += 1
        }

        // One active goal at a time: if this iPhone already has one, imported goals come in as history.
        let goalsHere = try context.fetch(FetchDescriptor<Goal>())
        var goalIDs = Set(goalsHere.map(\.id))
        var hasActiveGoal = goalsHere.contains { $0.isActive }
        for rec in goals.sorted(by: { $0.startDate > $1.startDate }) {
            if !goalIDs.insert(rec.id).inserted { r.skipped += 1; continue }
            let g = rec.model()
            if g.isActive { if hasActiveGoal { g.isActive = false } else { hasActiveGoal = true } }
            context.insert(g); r.other += 1
        }

        var checkInIDs = Set(try context.fetch(FetchDescriptor<CheckIn>()).map(\.id))
        for rec in checkIns {
            if !checkInIDs.insert(rec.id).inserted { r.skipped += 1; continue }
            context.insert(rec.model()); r.other += 1
        }

        do { try context.save() } catch { context.rollback(); throw error }

        for k in BackupSettings.keys where defaults.object(forKey: k) == nil {
            if let v = settings[k] { defaults.set(v.defaultsObject, forKey: k); r.settings += 1 }
        }
        return r
    }
}

// MARK: CSV

/// The food log as a spreadsheet: one row per logged entry. Read-only (import uses the JSON).
public enum BackupCSV {
    public static let columns = [
        "date", "time", "meal", "food", "brand", "source", "amount", "unit", "grams", "servings", "prep",
        "calories_kcal", "protein_g", "carbs_g", "fat_g", "fiber_g", "sugar_g", "sodium_mg", "sat_fat_g", "cholesterol_mg", "imported_from",
    ]
    /// So Excel reads the file as UTF-8 (food names with accents). Numbers and Google Sheets ignore it.
    public static let bom = "\u{FEFF}"

    /// `calendar` sets the time zone of the date and time columns. `mealName` gives the meal's name as you renamed it.
    public static func foodLog(_ b: NutritionBackup, calendar: Calendar = .current, mealName: (Meal) -> String = { $0.rawValue }) -> String {
        let foods = Dictionary(b.foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var lines = [columns.joined(separator: ",")]
        for e in b.logEntries.sorted(by: { $0.timestamp < $1.timestamp }) {
            let food = e.foodID.flatMap { foods[$0] }
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: e.timestamp)
            let date = "\(pad(c.year ?? 0, 4))-\(pad(c.month ?? 0, 2))-\(pad(c.day ?? 0, 2))"
            let time = "\(pad(c.hour ?? 0, 2)):\(pad(c.minute ?? 0, 2))"
            let source = food?.source.rawValue ?? (e.healthKey != nil ? "health" : "quickAdd")
            let t = e.total
            let row = [
                date, time, field(mealName(e.meal), text: true), field(e.name, text: true), field(food?.brand ?? "", text: true), source,
                e.amount > 0 ? num(e.amount) : "", e.amount > 0 ? e.unit.rawValue : "", e.grams > 0 ? num(e.grams, 1) : "",
                e.servings.map { num($0) } ?? "", e.prep == .none ? "" : e.prep.rawValue,
                num(t.kcal, 0), num(t.protein, 1), num(t.carbs, 1), num(t.fat, 1), num(t.fiber, 1), num(t.sugar, 1),
                num(t.sodiumMg, 0), num(t.satFat, 1), num(t.cholesterolMg, 0), field(e.sourceName, text: true),
            ]
            lines.append(row.joined(separator: ","))
        }
        return bom + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes a field with a comma, quote or line break (RFC 4180). Text that starts like a formula gets a leading apostrophe so a
    /// spreadsheet shows it instead of running it.
    static func field(_ s: String, text: Bool = false) -> String {
        var s = s
        if text, let first = s.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) { s = "'" + s }
        guard s.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Fixed-point with a dot whatever the locale, trailing zeros trimmed: 12.50 -> "12.5", 3.0 -> "3".
    static func num(_ v: Double, _ digits: Int = 2) -> String {
        guard v.isFinite else { return "" }
        var s = String(format: "%.\(digits)f", v)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s == "-0" ? "0" : s
    }

    private static func pad(_ n: Int, _ width: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }
}

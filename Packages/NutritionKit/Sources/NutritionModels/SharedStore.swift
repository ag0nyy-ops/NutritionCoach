import Foundation
import SwiftData
import NutritionCore

/// One SwiftData store (and one UserDefaults suite) in the App Group container, so the app,
/// widgets, and a future watchOS app all read and write the same data.
public enum SharedStore {
    public static let appGroup = "group.com.jay.NutritionCoach"

    /// UserDefaults is thread-safe, hence nonisolated(unsafe). Shared preferences (units, trend smoothing, ...). Falls back to standard defaults if the group is unavailable.
    /// On the Mac the app has no App Group (free team, no entitlement), so it keeps its own standard defaults and syncs over Wi-Fi.
    #if os(macOS)
    nonisolated(unsafe) public static let defaults: UserDefaults = .standard
    #else
    nonisolated(unsafe) public static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard
    #endif

    /// CloudKit sync is off. It needs the iCloud entitlement, which free Personal Teams can't
    /// provision. With a paid team: pass `cloudKitDatabase: .automatic` and add the iCloud capability.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(NutritionSchema.models)
        #if os(macOS)
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema, url: try macStoreURL(), cloudKitDatabase: .none)
        #else
        let config = inMemory
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration(schema: schema, groupContainer: .identifier(appGroup), cloudKitDatabase: .none)
        #endif
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// The FoodData Central key: the one typed in Settings, else the `USDA_FDC_API_KEY` build setting (Config/Secrets.xcconfig, which is
    /// git-ignored, through the app's Info.plist). Never written in source. Empty means USDA's shared, rate-limited DEMO_KEY.
    public static var usdaKey: String {
        let typed = (defaults.string(forKey: SettingsKey.usdaKey) ?? "").trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? (Bundle.main.object(forInfoDictionaryKey: "USDAFDCAPIKey") as? String ?? "").trimmingCharacters(in: .whitespaces) : typed
    }

    /// Where the key comes from, for the launch log. Never the key itself.
    public static var usdaKeySource: String {
        !(defaults.string(forKey: SettingsKey.usdaKey) ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? "Settings" : usdaKey.isEmpty ? "none (DEMO_KEY)" : "build setting"
    }

    /// A store at a file you choose (tests: open, close and reopen the same file to check old data still loads).
    public static func makeContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema(NutritionSchema.models)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
    }

    /// The Mac app's own store: ~/Library/Application Support/NutritionCoach/Nutrition.store (the app isn't sandboxed, so a fixed
    /// folder keeps it apart from other apps' default.store).
    public static func macStoreURL() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("NutritionCoach", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("Nutrition.store")
    }

    /// Where the store lives (for diagnostics).
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }
}

/// Keys for `@AppStorage(_, store: SharedStore.defaults)`.
public enum SettingsKey {
    public static let scoreTags = "scoreTags"            // comma separated: allergies and conditions for the food score
    public static let scoreAvoid = "scoreAvoid"          // comma separated words to always avoid
    public static let weightUnit = "weightUnit"          // WeightUnit raw value
    public static let trendAlpha = "trendAlpha"          // Double, EWMA smoothing factor
    public static let healthEnabled = "healthEnabled"    // Bool, Health connected
    public static let dailyPick = "dailyPick"            // DailyPick raw value
    public static let dampenOutliers = "dampenOutliers"  // Bool
    public static let limitsCardAdded = "limitsCardAdded"         // Bool: the Limits card was added to Summary once
    public static let nutrientCardsAdded = "nutrientCardsAdded"   // Bool: the three nutrient cards were added to Summary once
    public static let summaryLayout = "summaryLayout"   // JSON [SummaryCardConfig]: which cards the Summary shows, in order and size
    public static let showHighlights = "summaryShowHighlights"   // Bool, default true: the Highlights section under the Summary cards
    public static let pendingAction = "pendingAction"    // String: a screen a Shortcut, control or widget asked the app to open ("addFood", "addWeight")
    public static let activityCardEnabled = "activityCardEnabled"   // Bool: Activity rings access was asked for; the card may read HealthKit
    public static let dietSetupState = "dietSetupState"  // "shown" or "completed": the guided diet setup is offered once, never again on its own
    public static let photoCloud = "photoCloud"          // Bool, allow Private Cloud Compute for hard photos (default off)
    public static let profileSex = "profileSex"          // BiologicalSex raw value (seed for the expenditure estimate)
    public static let profileBirth = "profileBirth"      // Double, timeIntervalSince1970 of the birth date; 0 = unset
    public static let profileHeightCm = "profileHeightCm"
    public static let profileActivity = "profileActivity"   // ActivityLevel raw value
    public static let strategyMacros = "strategyMacros"        // JSON MacroSettings
    public static let strategySchedule = "strategySchedule"    // JSON CalorieSchedule
    public static let strategyPhases = "strategyPhases"        // JSON [DietPhase]
    public static let checkInWeekday = "checkInWeekday"        // Calendar weekday 1...7, default 1 (Sunday)
    public static let aggressiveStart = "aggressiveStart"      // timeIntervalSince1970 of the day a below-floor target was typed; 0 = none
    public static let onboardingDone = "onboardingDone"        // Bool: the goal setup flow has been shown once
    public static let lastTrendKg = "lastTrendKg"              // Double: latest trend weight in kg, so the coach floor can be derived anywhere
    public static let lastPhaseApplied = "lastPhaseApplied"    // UUID string of the last phase whose targets were written
    public static let goalPlanEnd = "goalPlanEnd"              // UUID of a goal plan's final maintain phase: after it, keep maintaining
    public static let nutrientTargets = "nutrientTargets"     // JSON {"sodium": NutrientTarget, ...}: your edits on top of NutrientTargets.defaults
    public static let mealNames = "mealNames"            // JSON {"breakfast":"Brekkie", ...}
    public static let usdaKey = "usdaAPIKey"             // FoodData Central key (free); DEMO_KEY when empty
    public static let changeWindow = "weightChangeWindow"   // "7d" etc, last pick on the changes card
    public static let showRaw = "chartShowRaw"           // chart toggles
    public static let show7Day = "chartShow7Day"
    public static let showWeekly = "chartShowWeekly"
    public static let reminderOn = "weighInReminderOn"   // Bool
    public static let reminderMinutes = "weighInReminderMinutes"   // minutes after midnight
}

/// The trend settings shared by the app and the widget.
public enum TrendSettings {
    public static func config() -> TrendConfig {
        let d = SharedStore.defaults
        let alpha = d.object(forKey: SettingsKey.trendAlpha) as? Double ?? TrendWeight.defaultAlpha
        let pick = DailyPick(rawValue: d.string(forKey: SettingsKey.dailyPick) ?? "") ?? .earliest
        let damp = d.object(forKey: SettingsKey.dampenOutliers) as? Bool ?? true
        return TrendConfig(alpha: alpha, dailyPick: pick, dampenOutliers: damp)
    }
    public static var unit: WeightUnit { WeightUnit(rawValue: SharedStore.defaults.string(forKey: SettingsKey.weightUnit) ?? "") ?? .lb }
}

/// The profile the expenditure estimate starts from (Mifflin–St Jeor × activity), until enough of your own data exists.
public enum EnergyProfile {
    public static func load(_ d: UserDefaults = SharedStore.defaults) -> SeedProfile? {
        guard let sex = BiologicalSex(rawValue: d.string(forKey: SettingsKey.profileSex) ?? ""),
              d.double(forKey: SettingsKey.profileBirth) != 0, d.double(forKey: SettingsKey.profileHeightCm) > 50 else { return nil }
        let activity = ActivityLevel(rawValue: d.string(forKey: SettingsKey.profileActivity) ?? "") ?? .light
        return SeedProfile(sex: sex, birthDate: Date(timeIntervalSince1970: d.double(forKey: SettingsKey.profileBirth)),
                           heightCm: d.double(forKey: SettingsKey.profileHeightCm), activity: activity)
    }
}

/// Phase 4 settings: macro rules, calorie schedule, diet phases, check-in day, aggressive-mode start.
public enum StrategyStore {
    private static var d: UserDefaults { SharedStore.defaults }
    private static func load<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
        d.string(forKey: key).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    private static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value), let s = String(data: data, encoding: .utf8) { d.set(s, forKey: key) }
    }

    public static var macros: MacroSettings { get { load(SettingsKey.strategyMacros, MacroSettings.self) ?? MacroSettings() } set { save(newValue, SettingsKey.strategyMacros) } }
    public static var schedule: CalorieSchedule { get { load(SettingsKey.strategySchedule, CalorieSchedule.self) ?? CalorieSchedule() } set { save(newValue, SettingsKey.strategySchedule) } }
    public static var phases: [DietPhase] { get { load(SettingsKey.strategyPhases, [DietPhase].self) ?? [] } set { save(newValue, SettingsKey.strategyPhases) } }
    public static var checkInWeekday: Int { get { let v = d.integer(forKey: SettingsKey.checkInWeekday); return (1...7).contains(v) ? v : 1 } set { d.set(newValue, forKey: SettingsKey.checkInWeekday) } }
    public static var aggressiveStart: Date? {
        get { let v = d.double(forKey: SettingsKey.aggressiveStart); return v == 0 ? nil : Date(timeIntervalSince1970: v) }
        set { d.set(newValue?.timeIntervalSince1970 ?? 0, forKey: SettingsKey.aggressiveStart) }
    }
    /// The Summary layout (card kinds, order, sizes). Unreadable or never set gives the default: rings, trend weight, expenditure.
    public static var summaryCards: [SummaryCardConfig] {
        get { SummaryLayout.decode(d.string(forKey: SettingsKey.summaryLayout)) }
        set { d.set(SummaryLayout.encode(newValue), forKey: SettingsKey.summaryLayout) }
    }
    /// Puts the Electrolytes, Key Minerals and Vitamins cards on Summary the first time this build runs. Only once, so a card you
    /// remove stays removed.
    public static func addNutrientCardsOnce() {
        guard !d.bool(forKey: SettingsKey.nutrientCardsAdded) else { return }
        summaryCards = SummaryLayout.addingNutrientCards(summaryCards)
        d.set(true, forKey: SettingsKey.nutrientCardsAdded)
    }
    /// Puts the Limits card on Summary the first time this build runs. Only once, so removing it sticks.
    public static func addLimitsCardOnce() {
        guard !d.bool(forKey: SettingsKey.limitsCardAdded) else { return }
        if !summaryCards.contains(where: { $0.kind == .limits }) { summaryCards = summaryCards + [.init(kind: .limits)] }
        d.set(true, forKey: SettingsKey.limitsCardAdded)
    }
    /// nil = never offered. "shown" or "completed" = it has been offered; it never presents itself again (the Plan tab has a row to redo it).
    public static var dietSetupState: String? {
        get { d.string(forKey: SettingsKey.dietSetupState) }
        set { if let newValue { d.set(newValue, forKey: SettingsKey.dietSetupState) } else { d.removeObject(forKey: SettingsKey.dietSetupState) } }
    }
    /// First time on the Plan tab with no program chosen: no phases, no guided answers, and it has never been offered.
    public static var shouldOfferDietSetup: Bool { dietSetupState == nil && macros.guided == nil && phases.isEmpty }
    public static var onboardingDone: Bool { get { d.bool(forKey: SettingsKey.onboardingDone) } set { d.set(newValue, forKey: SettingsKey.onboardingDone) } }
    /// The latest trend weight (kg), remembered so the floor can be derived anywhere without loading the weight history.
    public static var lastTrendKg: Double? {
        get { let v = d.double(forKey: SettingsKey.lastTrendKg); return v > 0 ? v : nil }
        set { d.set(newValue ?? 0, forKey: SettingsKey.lastTrendKg) }
    }
    /// The coach floor, max(1,200, BMR), derived live from the profile and the last trend weight (never a stale copy):
    /// editing the profile or logging a new weight moves it at once. 1,200 until there is a profile and a weight.
    public static var coachFloor: Double {
        guard let p = EnergyProfile.load(), let kg = lastTrendKg else { return StrategyLimits.coachFloor(bmr: nil) }
        return StrategyLimits.coachFloor(bmr: ExpenditureSeed.bmr(sex: p.sex, weightKg: kg, heightCm: p.heightCm, age: p.age(on: .now)))
    }

    /// The most recent check-in day on or before `today` (the check-in day you picked).
    public static func latestCheckInDay(today: Date, calendar: Calendar = .current) -> Date {
        let t = calendar.startOfDay(for: today)
        let wd = calendar.component(.weekday, from: t)
        let back = (wd - checkInWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -back, to: t)!
    }
}

/// Your daily nutrient targets: the defaults (`NutrientTargets.defaults`) with what you changed in Settings on top.
/// Kept in the shared defaults (no store change) and included in backups.
public enum NutrientTargetStore {
    public static func overrides(_ d: UserDefaults = SharedStore.defaults) -> [String: NutrientTarget] {
        d.string(forKey: SettingsKey.nutrientTargets).flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([String: NutrientTarget].self, from: $0) } ?? [:]
    }
    public static func targets(_ d: UserDefaults = SharedStore.defaults) -> [Nutrient: NutrientTarget] {
        NutrientTargets.resolved(overrides: overrides(d))
    }
    /// Saves one nutrient's target. Passing the default (or nil for "back to default") drops the override.
    public static func set(_ t: NutrientTarget?, for n: Nutrient, _ d: UserDefaults = SharedStore.defaults) {
        var o = overrides(d)
        if let t, t != NutrientTargets.defaults[n] ?? NutrientTarget() { o[n.rawValue] = t } else { o[n.rawValue] = nil }
        write(o, d)
    }
    public static func resetAll(_ d: UserDefaults = SharedStore.defaults) { d.removeObject(forKey: SettingsKey.nutrientTargets) }
    private static func write(_ o: [String: NutrientTarget], _ d: UserDefaults) {
        if o.isEmpty { d.removeObject(forKey: SettingsKey.nutrientTargets); return }
        if let data = try? JSONEncoder().encode(o), let s = String(data: data, encoding: .utf8) { d.set(s, forKey: SettingsKey.nutrientTargets) }
    }
}

import Foundation
import HealthKit
import SwiftData
import NutritionCore

/// A logged food, flattened so it can cross to a background task.
public struct HealthFoodEntry: Sendable {
    public let id: UUID
    public let name: String
    public let date: Date
    public let nutrition: Nutrition
    public let panel: NutrientAmounts
    /// Water in the food, in ml. Liquid counts it toward the water ring.
    public var waterML: Double = 0
}

/// Apple Health dietary data: every logged food is written as a Health "food" entry (energy, macros, water and every nutrient we
/// have), and your existing dietary history is imported without ever re-importing what this app wrote itself.
///
/// Health is also how this app, Liquid and Overload share numbers. Entries carry `HealthSyncApp` + `HealthSyncEntryID` so each app
/// skips its own and counts everyone else's once: Liquid's drinks land in the food log (sugar, carbs, protein, calories, caffeine,
/// electrolytes), and the water and caffeine written here count toward Liquid's rings.
public enum HealthNutrition {
    public static let entryKey = "NutritionCoachEntryID"
    public static let syncAppKey = "HealthSyncApp"
    public static let syncEntryKey = "HealthSyncEntryID"
    public static let appTag = "nutrition"
    /// Entry ids other apps used before HealthSync (Liquid's builds before the shared tags).
    static let legacyEntryKeys = ["LiquidEntryID"]
    public static let writeKey = "healthNutritionWrite"        // Bool, default on
    private static let store = HKHealthStore()

    // MARK: types

    public static func type(for n: Nutrient) -> HKQuantityType? {
        n.healthKitName.flatMap { HKQuantityType(HKQuantityTypeIdentifier(rawValue: "HKQuantityTypeIdentifier" + $0)) }
    }
    public static func unit(for n: Nutrient) -> HKUnit {
        switch n.unit { case .g: .gram(); case .mg: .gramUnit(with: .milli); case .mcg: HKUnit(from: "mcg") }
    }
    private static let energyType = HKQuantityType(.dietaryEnergyConsumed)
    private static let proteinType = HKQuantityType(.dietaryProtein)
    private static let carbsType = HKQuantityType(.dietaryCarbohydrates)
    private static let fatType = HKQuantityType(.dietaryFatTotal)
    private static let waterType = HKQuantityType(.dietaryWater)

    /// Every nutrition type we read and write.
    public static var allTypes: Set<HKQuantityType> {
        var s: Set<HKQuantityType> = [energyType, proteinType, carbsType, fatType, waterType]
        for n in Nutrient.allCases { if let t = type(for: n) { s.insert(t) } }
        return s
    }
    public static var foodCorrelation: HKCorrelationType { HKCorrelationType(.food) }
    static var writeEnabled: Bool { SharedStore.defaults.object(forKey: writeKey) as? Bool ?? true }

    // MARK: write

    static func metadata(for e: HealthFoodEntry) -> [String: Any] {
        [HKMetadataKeyFoodType: e.name, entryKey: e.id.uuidString, syncAppKey: appTag, syncEntryKey: e.id.uuidString]
    }

    /// Water in a weighed food, estimated from what isn't protein, carbs or fat: everything else is water plus about 1.5% ash
    /// (minerals). Close for most foods (apple 84% vs 86% measured, bread 38% vs 36%, chips 3%), and it never goes negative.
    /// Entries without a weight (Quick Add) have no estimate.
    public static func estimatedWaterML(grams: Double, nutrition n: Nutrition) -> Double {
        guard grams > 0, grams.isFinite else { return 0 }
        return max(0, grams * 0.985 - n.protein - n.carbs - n.fat)
    }

    static func samples(for e: HealthFoodEntry) -> [HKQuantitySample] {
        let meta = metadata(for: e)
        var out: [HKQuantitySample] = []
        func add(_ t: HKQuantityType, _ v: Double, _ u: HKUnit) {
            guard v > 0 else { return }
            out.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: u, doubleValue: v), start: e.date, end: e.date, metadata: meta))
        }
        add(energyType, e.nutrition.kcal, .kilocalorie())
        add(proteinType, e.nutrition.protein, .gram()); add(carbsType, e.nutrition.carbs, .gram()); add(fatType, e.nutrition.fat, .gram())
        add(waterType, e.waterML, .literUnit(with: .milli))
        let panel = healthPanel(for: e)
        for n in Nutrient.allCases {
            guard let t = type(for: n), let v = panel[n.rawValue] else { continue }       // only what is actually listed
            add(t, v, unit(for: n))
        }
        return out
    }

    /// The listed nutrients as Health gets them. Health has no "added sugars" type, so a label that lists only added sugars
    /// still counts as sugar (added sugars are part of total sugars). Totals kept on the entry's nutrition (fiber, sugar, sodium,
    /// saturated fat, cholesterol) fill in when the panel doesn't list them, so no logged sugar or sodium stays out of Health.
    static func healthPanel(for e: HealthFoodEntry) -> NutrientAmounts {
        var p = e.panel
        let sugar = max(p[Nutrient.sugar.rawValue] ?? 0, p[Nutrient.addedSugar.rawValue] ?? 0, e.nutrition.sugar)
        if sugar > 0 { p[Nutrient.sugar.rawValue] = sugar }
        let totals = [(Nutrient.fiber, e.nutrition.fiber), (.sodium, e.nutrition.sodiumMg),
                      (.saturatedFat, e.nutrition.satFat), (.cholesterol, e.nutrition.cholesterolMg)]
        for (n, v) in totals where p[n.rawValue] == nil && v > 0 { p[n.rawValue] = v }
        return p
    }

    /// Saves (or re-saves) one entry to Health. Safe to call repeatedly: it removes the previous copy first.
    public static func write(_ e: HealthFoodEntry) async {
        guard HKHealthStore.isHealthDataAvailable(), writeEnabled else { return }
        await removeStored(id: e.id)
        let samples = samples(for: e)
        guard !samples.isEmpty else { return }
        let corr = HKCorrelation(type: foodCorrelation, start: e.date, end: e.date, objects: Set(samples),
                                 metadata: metadata(for: e))
        try? await store.save(corr)
    }

    public static func remove(id: UUID) async {
        guard HKHealthStore.isHealthDataAvailable(), writeEnabled else { return }
        await removeStored(id: id)
    }

    private static func removeStored(id: UUID) async {
        let pred = HKQuery.predicateForObjects(withMetadataKey: entryKey, allowedValues: [id.uuidString])
        try? await store.deleteObjects(of: foodCorrelation, predicate: pred)
        for t in allTypes { try? await store.deleteObjects(of: t, predicate: pred) }
    }

    // MARK: import

    struct RawSample: Sendable {
        let start: Date, bundle: String, source: String, typeID: String, value: Double, foodType: String?
        /// The writing app's own id for the entry (HealthSync or a legacy key), when it tags one.
        var entryID: String? = nil
    }

    /// The import key for a sample's entry: the app's entry id when it tags one (so edits replace and deletes remove),
    /// else app + moment.
    static func key(_ s: RawSample) -> String {
        s.entryID.map { "\(s.bundle)|id:\($0)" } ?? legacyKey(s)
    }

    /// The key imports used before entry ids, kept so entries imported then are recognised instead of imported twice.
    static func legacyKey(_ s: RawSample) -> String { "\(s.bundle)|\(Int(s.start.timeIntervalSince1970))" }

    /// Groups samples written together (one tagged entry, or the same app at the same moment) into one food entry.
    static func group(_ samples: [RawSample]) -> [String: [RawSample]] {
        Dictionary(grouping: samples, by: key)
    }

    /// Reads one date range of dietary samples from every other app (skipping this app's own). Nil when any query failed
    /// (for example Health is locked), so callers never treat a failed read as "everything was deleted".
    static func fetch(from start: Date, to end: Date) async -> [RawSample]? {
        let own = Bundle.main.bundleIdentifier ?? ""
        return await withTaskGroup(of: [RawSample]?.self) { g in
            for t in allTypes {
                g.addTask {
                    let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: t, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
                                                    sortDescriptors: [SortDescriptor(\.startDate)])
                    let unit = unitFor(t)
                    guard let found = try? await d.result(for: HKHealthStore()) else { return nil }
                    return found.compactMap { s in
                        let meta = s.metadata ?? [:]
                        if meta[entryKey] != nil || meta[syncAppKey] as? String == appTag || s.sourceRevision.source.bundleIdentifier == own { return nil }    // our own writes
                        let id = (meta[syncEntryKey] as? String) ?? legacyEntryKeys.lazy.compactMap { meta[$0] as? String }.first
                        return RawSample(start: s.startDate, bundle: s.sourceRevision.source.bundleIdentifier, source: s.sourceRevision.source.name,
                                         typeID: t.identifier, value: s.quantity.doubleValue(for: unit), foodType: meta[HKMetadataKeyFoodType] as? String,
                                         entryID: id)
                    }
                }
            }
            var all: [RawSample] = []
            var failed = false
            for await part in g { if let part { all += part } else { failed = true } }
            return failed ? nil : all
        }
    }

    /// The HKUnit a type is read in (kcal, g, mg, mcg, mL).
    static func unitFor(_ t: HKQuantityType) -> HKUnit {
        if t == energyType { return .kilocalorie() }
        if t == proteinType || t == carbsType || t == fatType { return .gram() }
        if t.identifier == HKQuantityTypeIdentifier.dietaryWater.rawValue { return .literUnit(with: .milli) }
        if let n = Nutrient.allCases.first(where: { type(for: $0) == t }) { return unit(for: n) }
        return .gram()
    }

    /// One imported entry per group, or nil if it carries no calories/macros (e.g. only water or caffeine). A tagged entry from one of
    /// the linked apps (a Liquid drink) also counts with no calories when it carries any nutrient (a diet cola's caffeine and sodium);
    /// plain water never does.
    static func entry(from group: [RawSample]) -> (nutrition: Nutrition, panel: NutrientAmounts, title: String, source: String, date: Date, key: String, legacyKey: String)? {
        guard let first = group.first else { return nil }
        func v(_ t: HKQuantityType) -> Double? { group.first { $0.typeID == t.identifier }?.value }
        var panel: NutrientAmounts = [:]
        for n in Nutrient.allCases { if let t = type(for: n), let x = v(t) { panel[n.rawValue] = x } }
        let p = v(proteinType) ?? 0, c = v(carbsType) ?? 0, f = v(fatType) ?? 0
        let kcal = v(energyType) ?? (p * 4 + c * 4 + f * 9)
        let linked = first.entryID != nil && panel.values.contains { $0 > 0 }
        guard kcal > 0 || linked else { return nil }
        let nutrition = Nutrition(kcal: kcal, protein: p, carbs: c, fat: f, fiber: panel[Nutrient.fiber.rawValue] ?? 0, sugar: panel[Nutrient.sugar.rawValue] ?? 0,
                                  sodiumMg: panel[Nutrient.sodium.rawValue] ?? 0, satFat: panel[Nutrient.saturatedFat.rawValue] ?? 0,
                                  cholesterolMg: panel[Nutrient.cholesterol.rawValue] ?? 0)
        let title = group.compactMap(\.foodType).first { !$0.isEmpty } ?? "Imported food"
        return (nutrition, panel, title, first.source, first.start, key(first), legacyKey(first))
    }
}

/// Runs the Health dietary import in the background and reports progress. One import at a time; resumable; incremental afterwards.
@MainActor @Observable public final class HealthImportModel {
    public static let shared = HealthImportModel()
    public var progress = 0.0
    public var isRunning = false
    public var imported = 0

    private let doneKey = "healthNutritionImportDone"
    private let cursorKey = "healthNutritionImportCursor"
    public var isDone: Bool { SharedStore.defaults.bool(forKey: doneKey) }

    /// Starts (or resumes) the import. After the first complete pass it only re-scans the last few days.
    public func start(context: ModelContext, calendar: Calendar = .current) {
        guard !isRunning, HKHealthStore.isHealthDataAvailable() else { return }
        isRunning = true; progress = 0
        Task {
            await run(context: context, calendar: calendar)
            isRunning = false
        }
    }

    private func run(context: ModelContext, calendar: Calendar) async {
        let d = SharedStore.defaults
        let now = Date()
        var from: Date
        if isDone {
            from = calendar.date(byAdding: .day, value: -3, to: (d.object(forKey: cursorKey) as? Date) ?? now) ?? now
        } else if let c = d.object(forKey: cursorKey) as? Date {
            from = c
        } else {
            let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.dietaryEnergyConsumed))],
                                            sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
            guard let first = ((try? await q.result(for: HKHealthStore())) ?? []).first else { d.set(true, forKey: doneKey); return }
            from = first.startDate
        }
        from = calendar.dateInterval(of: .month, for: from)?.start ?? from
        let importedEntries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.healthKey != nil }))) ?? []
        var byKey: [String: LogEntry] = [:]
        for e in importedEntries { if let k = e.healthKey, byKey[k] == nil { byKey[k] = e } }
        var seen = Set(byKey.keys)
        let totalMonths = max(1, calendar.dateComponents([.month], from: from, to: now).month.map { $0 + 1 } ?? 1)
        var month = from, index = 0
        while month <= now {
            let next = calendar.date(byAdding: .month, value: 1, to: month) ?? now.addingTimeInterval(86_400 * 31)
            let raw = await HealthNutrition.fetch(from: month, to: next)
            let groups = HealthNutrition.group(raw ?? [])
            var live = Set<String>()
            for (_, g) in groups {
                guard let e = HealthNutrition.entry(from: g) else { continue }
                live.insert(e.key)
                // Tagged entries (Liquid's drinks) are matched by id: an edit there updates the copy here.
                if e.key != e.legacyKey, let old = byKey[e.key] ?? byKey[e.legacyKey] {
                    if old.healthKey != e.key { byKey[e.key] = old; old.healthKey = e.key; seen.insert(e.key) }
                    if old.quickAdd != e.nutrition { old.quickAdd = e.nutrition }
                    if old.extras != e.panel { old.extras = e.panel }
                    if old.title != e.title { old.title = e.title }
                    if old.timestamp != e.date { old.timestamp = e.date; old.day = calendar.startOfDay(for: e.date) }
                    continue
                }
                guard !seen.contains(e.key) else { continue }
                seen.insert(e.key)
                let log = LogEntry(food: nil, grams: 0, meal: FoodRepository.defaultMeal(at: e.date, calendar: calendar), timestamp: e.date, calendar: calendar)
                log.quickAdd = e.nutrition; log.extras = e.panel; log.title = e.title; log.sourceName = e.source; log.healthKey = e.key
                context.insert(log); byKey[e.key] = log; imported += 1
            }
            // A tagged entry deleted in its own app (or edited down to plain water) goes here too. Only after a read that fully
            // worked, and only for entries dated inside the window just read.
            if raw != nil {
                for (k, log) in byKey where k.contains("|id:") && !live.contains(k) && log.timestamp >= month && log.timestamp < next {
                    byKey[k] = nil; seen.remove(k)
                    context.delete(log)
                }
            }
            try? context.save()
            index += 1; progress = min(1, Double(index) / Double(totalMonths))
            d.set(min(next, now), forKey: cursorKey)
            month = next
            await Task.yield()
        }
        d.set(true, forKey: doneKey)
        progress = 1
    }
}

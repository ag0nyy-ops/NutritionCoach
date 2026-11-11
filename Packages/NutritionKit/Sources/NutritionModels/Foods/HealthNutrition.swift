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
}

/// Apple Health dietary data: every logged food is written as a Health "food" entry (energy, macros and every nutrient we have),
/// and your existing dietary history is imported without ever re-importing what this app wrote itself.
public enum HealthNutrition {
    public static let entryKey = "NutritionCoachEntryID"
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

    /// Every nutrition type we read and write.
    public static var allTypes: Set<HKQuantityType> {
        var s: Set<HKQuantityType> = [energyType, proteinType, carbsType, fatType, HKQuantityType(.dietaryWater)]
        for n in Nutrient.allCases { if let t = type(for: n) { s.insert(t) } }
        return s
    }
    public static var foodCorrelation: HKCorrelationType { HKCorrelationType(.food) }
    static var writeEnabled: Bool { SharedStore.defaults.object(forKey: writeKey) as? Bool ?? true }

    // MARK: write

    static func samples(for e: HealthFoodEntry) -> [HKQuantitySample] {
        let meta: [String: Any] = [HKMetadataKeyFoodType: e.name, entryKey: e.id.uuidString]
        var out: [HKQuantitySample] = []
        func add(_ t: HKQuantityType, _ v: Double, _ u: HKUnit) {
            guard v > 0 else { return }
            out.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: u, doubleValue: v), start: e.date, end: e.date, metadata: meta))
        }
        add(energyType, e.nutrition.kcal, .kilocalorie())
        add(proteinType, e.nutrition.protein, .gram()); add(carbsType, e.nutrition.carbs, .gram()); add(fatType, e.nutrition.fat, .gram())
        for n in Nutrient.allCases {
            guard let t = type(for: n), let v = e.panel[n.rawValue] else { continue }       // only what is actually listed
            add(t, v, unit(for: n))
        }
        return out
    }

    /// Saves (or re-saves) one entry to Health. Safe to call repeatedly: it removes the previous copy first.
    public static func write(_ e: HealthFoodEntry) async {
        guard HKHealthStore.isHealthDataAvailable(), writeEnabled else { return }
        await removeStored(id: e.id)
        let samples = samples(for: e)
        guard !samples.isEmpty else { return }
        let corr = HKCorrelation(type: foodCorrelation, start: e.date, end: e.date, objects: Set(samples),
                                 metadata: [HKMetadataKeyFoodType: e.name, entryKey: e.id.uuidString])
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
    }

    /// Groups samples written together (same app, same moment) into one food entry.
    static func group(_ samples: [RawSample]) -> [String: [RawSample]] {
        Dictionary(grouping: samples) { "\($0.bundle)|\(Int($0.start.timeIntervalSince1970))" }
    }

    /// Reads one date range of dietary samples from every other app (skipping this app's own).
    static func fetch(from start: Date, to end: Date) async -> [RawSample] {
        let own = Bundle.main.bundleIdentifier ?? ""
        return await withTaskGroup(of: [RawSample].self) { g in
            for t in allTypes {
                g.addTask {
                    let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: t, predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
                                                    sortDescriptors: [SortDescriptor(\.startDate)])
                    let unit = unitFor(t)
                    return ((try? await d.result(for: HKHealthStore())) ?? []).compactMap { s in
                        if s.metadata?[entryKey] != nil || s.sourceRevision.source.bundleIdentifier == own { return nil }    // our own writes
                        return RawSample(start: s.startDate, bundle: s.sourceRevision.source.bundleIdentifier, source: s.sourceRevision.source.name,
                                         typeID: t.identifier, value: s.quantity.doubleValue(for: unit), foodType: s.metadata?[HKMetadataKeyFoodType] as? String)
                    }
                }
            }
            var all: [RawSample] = []
            for await part in g { all += part }
            return all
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

    /// One imported entry per group, or nil if it carries no calories/macros (e.g. only water or caffeine).
    static func entry(from group: [RawSample]) -> (nutrition: Nutrition, panel: NutrientAmounts, title: String, source: String, date: Date, key: String)? {
        guard let first = group.first else { return nil }
        func v(_ t: HKQuantityType) -> Double? { group.first { $0.typeID == t.identifier }?.value }
        var panel: NutrientAmounts = [:]
        for n in Nutrient.allCases { if let t = type(for: n), let x = v(t) { panel[n.rawValue] = x } }
        let p = v(proteinType) ?? 0, c = v(carbsType) ?? 0, f = v(fatType) ?? 0
        let kcal = v(energyType) ?? (p * 4 + c * 4 + f * 9)
        guard kcal > 0 else { return nil }
        let nutrition = Nutrition(kcal: kcal, protein: p, carbs: c, fat: f, fiber: panel[Nutrient.fiber.rawValue] ?? 0, sugar: panel[Nutrient.sugar.rawValue] ?? 0,
                                  sodiumMg: panel[Nutrient.sodium.rawValue] ?? 0, satFat: panel[Nutrient.saturatedFat.rawValue] ?? 0,
                                  cholesterolMg: panel[Nutrient.cholesterol.rawValue] ?? 0)
        let title = group.compactMap(\.foodType).first { !$0.isEmpty } ?? "Imported food"
        return (nutrition, panel, title, first.source, first.start, "\(first.bundle)|\(Int(first.start.timeIntervalSince1970))")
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
        let existing = Set(((try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.healthKey != nil }))) ?? []).compactMap(\.healthKey))
        var seen = existing
        let totalMonths = max(1, calendar.dateComponents([.month], from: from, to: now).month.map { $0 + 1 } ?? 1)
        var month = from, index = 0
        while month <= now {
            let next = calendar.date(byAdding: .month, value: 1, to: month) ?? now.addingTimeInterval(86_400 * 31)
            let groups = HealthNutrition.group(await HealthNutrition.fetch(from: month, to: next))
            for (_, g) in groups {
                guard let e = HealthNutrition.entry(from: g), !seen.contains(e.key) else { continue }
                seen.insert(e.key)
                let log = LogEntry(food: nil, grams: 0, meal: FoodRepository.defaultMeal(at: e.date, calendar: calendar), timestamp: e.date, calendar: calendar)
                log.quickAdd = e.nutrition; log.extras = e.panel; log.title = e.title; log.sourceName = e.source; log.healthKey = e.key
                context.insert(log); imported += 1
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

import Foundation
import SwiftData
import NutritionCore

/// Turns the store into key -> JSON records for phone <-> Mac sync, and applies records from the other device. Reuses the backup
/// records, so anything a backup carries also syncs. Keys are "<kind>:<id>"; the payload is canonical JSON (sorted keys, dates as
/// stored), so the same record gives the same bytes on both devices.
///
/// The transport (PeerSync) lives in the app; this file only knows records.
@MainActor
public final class NutritionSync {
    /// What the app does around a synced change. On the iPhone these write to and remove from Health; on the Mac they stay empty
    /// (Health doesn't exist there).
    public struct Hooks {
        public var logSaved: @MainActor (LogEntry) -> Void
        public var logRemoving: @MainActor (LogEntry) -> Void
        public var weightSaved: @MainActor (WeightEntry) -> Void
        public var weightRemoving: @MainActor (WeightEntry) -> Void
        public init(logSaved: @escaping @MainActor (LogEntry) -> Void = { _ in }, logRemoving: @escaping @MainActor (LogEntry) -> Void = { _ in },
                    weightSaved: @escaping @MainActor (WeightEntry) -> Void = { _ in }, weightRemoving: @escaping @MainActor (WeightEntry) -> Void = { _ in }) {
            self.logSaved = logSaved; self.logRemoving = logRemoving
            self.weightSaved = weightSaved; self.weightRemoving = weightRemoving
        }
    }

    /// Apply order: foods before the logs that point at them, settings first so units are right when views refresh.
    static let kinds = ["setting", "food", "recipe", "weight", "body", "log", "day", "target", "estimate", "goal", "checkin"]

    private let context: ModelContext
    private let defaults: UserDefaults
    private let hooks: Hooks

    public init(context: ModelContext, defaults: UserDefaults = SharedStore.defaults, hooks: Hooks = Hooks()) {
        self.context = context
        self.defaults = defaults
        self.hooks = hooks
    }

    // MARK: Export

    public func items() throws -> [String: Data] {
        var out: [String: Data] = [:]
        func put<T: Encodable>(_ kind: String, _ id: String, _ value: T) throws { out["\(kind):\(id)"] = try Self.encode(value) }

        for (k, v) in BackupSettings.read(defaults) { try put("setting", k, v) }
        for m in try context.fetch(FetchDescriptor<FoodItem>()) { try put("food", m.id.uuidString, FoodRecord(m)) }
        for m in try context.fetch(FetchDescriptor<Recipe>()) { try put("recipe", m.id.uuidString, RecipeRecord(m)) }
        for m in try context.fetch(FetchDescriptor<WeightEntry>()) { try put("weight", m.id.uuidString, WeightRecord(m)) }
        for m in try context.fetch(FetchDescriptor<BodyMetricEntry>()) { try put("body", m.id.uuidString, BodyMetricRecord(m)) }
        for m in try context.fetch(FetchDescriptor<LogEntry>()) { try put("log", m.id.uuidString, Self.logRecord(m)) }
        for m in try context.fetch(FetchDescriptor<DayStatus>()) { try put("day", Self.dayKey(m.day), DayStatusRecord(m)) }
        for m in try context.fetch(FetchDescriptor<DailyTarget>()) { try put("target", m.id.uuidString, TargetRecord(m)) }
        for m in try context.fetch(FetchDescriptor<ExpenditureEstimate>()) { try put("estimate", m.id.uuidString, ExpenditureRecord(m)) }
        for m in try context.fetch(FetchDescriptor<Goal>()) { try put("goal", m.id.uuidString, GoalRecord(m)) }
        for m in try context.fetch(FetchDescriptor<CheckIn>()) { try put("checkin", m.id.uuidString, CheckInRecord(m)) }
        return out
    }

    // MARK: Apply

    /// Stores `upserts` (replacing records with the same key) and deletes `deletes`, then saves once. Nothing is kept if the save fails.
    public func apply(upserts: [String: Data], deletes: [String]) throws {
        cache = [:]
        defer { cache = [:] }
        var savedLogs: [UUID] = [], savedWeights: [UUID] = []
        let byKind = Dictionary(grouping: upserts, by: { Self.kind(of: $0.key) })
        let deleteByKind = Dictionary(grouping: deletes, by: { Self.kind(of: $0) })
        let dec = JSONDecoder()

        // Deletes first, logs before foods (deleting a food would only unlink its logs).
        for kind in Self.kinds.reversed() {
            for key in deleteByKind[kind] ?? [] { try delete(kind: kind, id: Self.id(of: key)) }
        }

        for kind in Self.kinds {
            for (key, data) in byKind[kind] ?? [] {
                let id = Self.id(of: key)
                switch kind {
                case "setting":
                    defaults.set(try dec.decode(BackupValue.self, from: data).defaultsObject, forKey: id)
                case "food":
                    let rec = try dec.decode(FoodRecord.self, from: data)
                    if let m = try fetchOne(FoodItem.self, rec.id) { Self.copy(rec, into: m) }
                    else { let m = rec.model(); context.insert(m); cache[ObjectIdentifier(FoodItem.self), default: [:]][rec.id] = m }
                case "recipe":
                    let rec = try dec.decode(RecipeRecord.self, from: data)
                    try replace(Recipe.self, rec.id, with: rec.model())
                case "weight":
                    let rec = try dec.decode(WeightRecord.self, from: data)
                    try replace(WeightEntry.self, rec.id, with: rec.model())
                    savedWeights.append(rec.id)
                case "body":
                    let rec = try dec.decode(BodyMetricRecord.self, from: data)
                    try replace(BodyMetricEntry.self, rec.id, with: rec.model())
                case "log":
                    let rec = try dec.decode(LogRecord.self, from: data)
                    let food = try rec.foodID.flatMap { try fetchOne(FoodItem.self, $0) }
                    // Index first: model(food:) inserts itself through the relationship, and an index built after that would
                    // hand replace() the new log as the "old" one, deleting it.
                    _ = try index(LogEntry.self)
                    try replace(LogEntry.self, rec.id, with: rec.model(food: food))
                    savedLogs.append(rec.id)
                case "day":
                    let rec = try dec.decode(DayStatusRecord.self, from: data)
                    let d = rec.day
                    let same = try context.fetch(FetchDescriptor<DayStatus>(predicate: #Predicate { $0.day == d }))
                    if let s = same.first { s.isComplete = rec.isComplete; same.dropFirst().forEach(context.delete) }
                    else { context.insert(rec.model()) }
                case "target":
                    let rec = try dec.decode(TargetRecord.self, from: data)
                    try replace(DailyTarget.self, rec.id, with: rec.model())
                case "estimate":
                    let rec = try dec.decode(ExpenditureRecord.self, from: data)
                    try replace(ExpenditureEstimate.self, rec.id, with: rec.model())
                case "goal":
                    let rec = try dec.decode(GoalRecord.self, from: data)
                    try replace(Goal.self, rec.id, with: rec.model())
                case "checkin":
                    let rec = try dec.decode(CheckInRecord.self, from: data)
                    try replace(CheckIn.self, rec.id, with: rec.model())
                default:
                    continue                             // a newer app's record type: ignore rather than fail the round
                }
            }
        }

        do { try context.save() } catch { context.rollback(); throw error }

        for id in savedLogs { if let e = try fetchOne(LogEntry.self, id) { hooks.logSaved(e) } }
        for id in savedWeights { if let e = try fetchOne(WeightEntry.self, id) { hooks.weightSaved(e) } }
    }

    private func delete(kind: String, id: String) throws {
        switch kind {
        case "setting": defaults.removeObject(forKey: id)
        case "food": try remove(FoodItem.self, id)
        case "recipe": try remove(Recipe.self, id)
        case "weight":
            if let u = UUID(uuidString: id), let e = try fetchOne(WeightEntry.self, u) { hooks.weightRemoving(e); try remove(WeightEntry.self, id) }
        case "body": try remove(BodyMetricEntry.self, id)
        case "log":
            if let u = UUID(uuidString: id), let e = try fetchOne(LogEntry.self, u) { hooks.logRemoving(e); try remove(LogEntry.self, id) }
        case "day":
            guard let t = Double(id) else { return }
            let d = Date(timeIntervalSinceReferenceDate: t)
            for s in try context.fetch(FetchDescriptor<DayStatus>(predicate: #Predicate { $0.day == d })) { context.delete(s) }
        case "target": try remove(DailyTarget.self, id)
        case "estimate": try remove(ExpenditureEstimate.self, id)
        case "goal": try remove(Goal.self, id)
        case "checkin": try remove(CheckIn.self, id)
        default: break
        }
    }

    // MARK: Helpers

    /// One fetch per model type per apply, then lookups by id (a first sync can carry thousands of records).
    private var cache: [ObjectIdentifier: [UUID: any PersistentModel]] = [:]

    private func index<T: PersistentModel & SyncIdentified>(_ type: T.Type) throws -> [UUID: any PersistentModel] {
        if let c = cache[ObjectIdentifier(type)] { return c }
        var c: [UUID: any PersistentModel] = [:]
        for m in try context.fetch(FetchDescriptor<T>()) where c[m.syncID] == nil { c[m.syncID] = m }
        cache[ObjectIdentifier(type)] = c
        return c
    }

    private func fetchOne<T: PersistentModel & SyncIdentified>(_ type: T.Type, _ id: UUID) throws -> T? {
        try index(type)[id] as? T
    }

    private func replace<T: PersistentModel & SyncIdentified>(_ type: T.Type, _ id: UUID, with new: T) throws {
        if let old = try fetchOne(type, id) { context.delete(old) }
        context.insert(new)
        cache[ObjectIdentifier(type), default: [:]][id] = new
    }

    private func remove<T: PersistentModel & SyncIdentified>(_ type: T.Type, _ id: String) throws {
        guard let u = UUID(uuidString: id), let m = try fetchOne(type, u) else { return }
        context.delete(m)
        cache[ObjectIdentifier(type)]?[u] = nil
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        // Default date strategy: seconds since 2001 as a Double, exactly what Date and SwiftData hold, so a record never changes
        // its bytes by being copied (a lossy conversion would make two devices disagree forever).
        return try e.encode(value)
    }

    /// The display name and total in a backup record depend on the food; leaving them out keeps a food edit from touching every log.
    static func logRecord(_ m: LogEntry) -> LogRecord {
        var r = LogRecord(m)
        r.name = ""
        r.total = Nutrition()
        return r
    }

    static func dayKey(_ d: Date) -> String { String(d.timeIntervalSinceReferenceDate) }
    static func kind(of key: String) -> String { String(key.prefix { $0 != ":" }) }
    static func id(of key: String) -> String {
        guard let i = key.firstIndex(of: ":") else { return key }
        return String(key[key.index(after: i)...])
    }

    /// Foods are edited in place: deleting and reinserting one would unlink every log that points at it.
    static func copy(_ r: FoodRecord, into m: FoodItem) {
        m.name = r.name; m.brand = r.brand; m.barcode = r.barcode; m.externalID = r.externalID
        m.source = r.source; m.state = r.state; m.per100g = r.per100g; m.servingGrams = r.servingGrams; m.servingLabel = r.servingLabel
        m.cookedYield = r.cookedYield; m.micros = r.micros
        m.lastAmount = r.lastAmount; m.lastUnit = r.lastUnit; m.lastPrep = r.lastPrep
        m.recipeID = r.recipeID; m.isFavorite = r.isFavorite; m.useCount = r.useCount; m.lastUsed = r.lastUsed
    }
}

/// The record id every synced model carries (DayStatus is keyed by its day instead).
protocol SyncIdentified { var syncID: UUID { get } }
extension FoodItem: SyncIdentified { var syncID: UUID { id } }
extension Recipe: SyncIdentified { var syncID: UUID { id } }
extension WeightEntry: SyncIdentified { var syncID: UUID { id } }
extension BodyMetricEntry: SyncIdentified { var syncID: UUID { id } }
extension LogEntry: SyncIdentified { var syncID: UUID { id } }
extension DailyTarget: SyncIdentified { var syncID: UUID { id } }
extension ExpenditureEstimate: SyncIdentified { var syncID: UUID { id } }
extension Goal: SyncIdentified { var syncID: UUID { id } }
extension CheckIn: SyncIdentified { var syncID: UUID { id } }

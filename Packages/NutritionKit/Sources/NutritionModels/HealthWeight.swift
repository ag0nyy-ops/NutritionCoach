import Foundation
import HealthKit
import SwiftData
import NutritionCore

/// Body-mass bridge to Apple Health. Shared via this package so the workout app reads the same data.
public struct DayActivity: Sendable, Equatable {
    public var steps = 0.0, activeKcal = 0.0, basalKcal = 0.0
    public var burned: Double { activeKcal + basalKcal }
    public var isEmpty: Bool { steps == 0 && burned == 0 }
    public init(steps: Double = 0, activeKcal: Double = 0, basalKcal: Double = 0) { self.steps = steps; self.activeKcal = activeKcal; self.basalKcal = basalKcal }
}

/// Today's water and caffeine from Health, whichever app logged them (Liquid writes both; food logged here can carry caffeine too).
public struct DayDrinks: Sendable, Equatable {
    public var waterMl = 0.0, caffeineMg = 0.0
    public var isEmpty: Bool { waterMl == 0 && caffeineMg == 0 }
    public init(waterMl: Double = 0, caffeineMg: Double = 0) { self.waterMl = waterMl; self.caffeineMg = caffeineMg }
}

public struct HealthWeightStore: Sendable {
    public struct Sample: Sendable { public let uuid: UUID; public let date: Date; public let kg: Double; public let source: String }

    private let store = HKHealthStore()
    private let type = HKQuantityType(.bodyMass)
    private let fatType = HKQuantityType(.bodyFatPercentage)
    private let leanType = HKQuantityType(.leanBodyMass)
    private let stepsType = HKQuantityType(.stepCount)
    private let activeType = HKQuantityType(.activeEnergyBurned)
    private let basalType = HKQuantityType(.basalEnergyBurned)

    public init() {}

    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    public func requestAuthorization() async throws {
        let nutrition = HealthNutrition.allTypes
        try await store.requestAuthorization(toShare: Set<HKSampleType>([type]).union(nutrition),   // correlation types can't be authorized; saving one needs only its members
                                             read: Set<HKObjectType>([type, fatType, leanType, stepsType, activeType, basalType]).union(nutrition))
    }

    /// Sex, birth date and height from Health, for the expenditure seed. Asks for read access to just those three.
    public struct Characteristics: Sendable { public var sex: BiologicalSex?; public var birthDate: Date?; public var heightCm: Double? }
    public func characteristics() async -> Characteristics {
        guard isAvailable else { return Characteristics() }
        let height = HKQuantityType(.height)
        try? await store.requestAuthorization(toShare: [], read: [HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex), height])
        var c = Characteristics()
        if let s = try? store.biologicalSex().biologicalSex {
            switch s { case .male: c.sex = .male; case .female: c.sex = .female; case .other: c.sex = .unspecified; default: break }
        }
        if let comps = try? store.dateOfBirthComponents() { c.birthDate = Calendar.current.date(from: comps) }
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: height)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        if let h = try? await d.result(for: store).first { c.heightCm = h.quantity.doubleValue(for: .meterUnit(with: .centi)) }
        return c
    }

    public func samples(since: Date? = nil) async throws -> [Sample] {
        let pred = since.map { HKQuery.predicateForSamples(withStart: $0, end: nil) }
        let desc = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: pred)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await desc.result(for: store).map {
            Sample(uuid: $0.uuid, date: $0.startDate, kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)), source: $0.sourceRevision.source.name)
        }
    }

    /// Steps and energy burned for one day (sums over all sources; Health already de-duplicates iPhone vs Watch).
    public func activity(on day: Date, calendar: Calendar = .current) async -> DayActivity {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        func sum(_ t: HKQuantityType, _ unit: HKUnit) async -> Double {
            let pred = HKQuery.predicateForSamples(withStart: start, end: end)
            let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: t, predicate: pred), options: .cumulativeSum)
            return (try? await d.result(for: store))??.sumQuantity()?.doubleValue(for: unit) ?? 0
        }
        return DayActivity(steps: await sum(stepsType, .count()), activeKcal: await sum(activeType, .kilocalorie()), basalKcal: await sum(basalType, .kilocalorie()))
    }

    /// Water (mL) and caffeine (mg) summed over the day. Reading needs the nutrition read access the app already asks for.
    public func drinks(on day: Date, calendar: Calendar = .current) async -> DayDrinks {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        func sum(_ t: HKQuantityType, _ unit: HKUnit) async -> Double {
            let pred = HKQuery.predicateForSamples(withStart: start, end: end)
            let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: t, predicate: pred), options: .cumulativeSum)
            return (try? await d.result(for: store))??.sumQuantity()?.doubleValue(for: unit) ?? 0
        }
        return DayDrinks(waterMl: await sum(HKQuantityType(.dietaryWater), .literUnit(with: .milli)),
                         caffeineMg: await sum(HKQuantityType(.dietaryCaffeine), .gramUnit(with: .milli)))
    }

    public func activity(days: Int, endingOn end: Date = .now, calendar: Calendar = .current) async -> [(day: Date, activity: DayActivity)] {
        var out: [(Date, DayActivity)] = []
        for i in stride(from: days - 1, through: 0, by: -1) {
            guard let d = calendar.date(byAdding: .day, value: -i, to: calendar.startOfDay(for: end)) else { continue }
            out.append((d, await activity(on: d, calendar: calendar)))
        }
        return out
    }

    public struct BodySample: Sendable { public let uuid: UUID; public let kind: BodyMetric; public let date: Date; public let value: Double; public let source: String }

    /// Body-fat % (0-100) and lean mass (kg) samples, e.g. from a smart scale.
    public func bodyComposition(since: Date? = nil) async throws -> [BodySample] {
        func query(_ type: HKQuantityType) async throws -> [HKQuantitySample] {
            let pred = since.map { HKQuery.predicateForSamples(withStart: $0, end: nil) }
            return try await HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: pred)],
                                                     sortDescriptors: [SortDescriptor(\.startDate)]).result(for: store)
        }
        let f = try await query(fatType).map { BodySample(uuid: $0.uuid, kind: .bodyFat, date: $0.startDate, value: $0.quantity.doubleValue(for: .percent()) * 100, source: $0.sourceRevision.source.name) }
        let l = try await query(leanType).map { BodySample(uuid: $0.uuid, kind: .leanMass, date: $0.startDate, value: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)), source: $0.sourceRevision.source.name) }
        return f + l
    }

    /// Writes a weigh-in to Health and returns the sample uuid.
    public func save(kg: Double, date: Date) async throws -> UUID {
        let s = HKQuantitySample(type: type, quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
                                 start: date, end: date)
        try await store.save(s)
        return s.uuid
    }

    public func delete(uuid: UUID) async throws {
        let pred = HKQuery.predicateForObject(with: uuid)
        try await store.deleteObjects(of: type, predicate: pred)
    }
}

@MainActor public enum WeightLog {
    /// Adds a manual weigh-in, writing it to Health first (if allowed) so it's tagged and never re-imported.
    @discardableResult
    public static func add(kg: Double, date: Date = .now, context: ModelContext, health: HealthWeightStore?) async -> WeightEntry {
        let uuid = try? await health?.save(kg: kg, date: date)
        let e = WeightEntry(date: date, kg: kg, healthKitUUID: uuid)
        context.insert(e)
        try? context.save()
        return e
    }

    /// Pulls Health body-mass samples we don't already have. Returns the number imported.
    @discardableResult
    public static func importFromHealth(context: ModelContext, health: HealthWeightStore, since: Date? = nil) async throws -> Int {
        let samples = try await health.samples(since: since).filter { (20...400).contains($0.kg) }       // the same range manual entry enforces
        let existing = try context.fetch(FetchDescriptor<WeightEntry>())
        let known = Dictionary(existing.compactMap { e in e.healthKitUUID.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for s in samples {
            if let e = known[s.uuid] {
                if e.sourceName.isEmpty, !s.source.isEmpty { e.sourceName = s.source; changed = true }   // backfill older imports
            } else {
                context.insert(WeightEntry(date: s.date, kg: s.kg, source: "healthkit", healthKitUUID: s.uuid, sourceName: s.source)); changed = true
            }
        }
        let fresh = samples.filter { known[$0.uuid] == nil }
        if changed { try context.save() }
        try await importBodyComposition(context: context, health: health, since: since)
        return fresh.count
    }

    /// Imports body-fat / lean-mass samples we don't have yet. Silent if the scale doesn't write them (or access is off).
    static func importBodyComposition(context: ModelContext, health: HealthWeightStore, since: Date?) async throws {
        let samples = (try? await health.bodyComposition(since: since)) ?? []
        guard !samples.isEmpty else { return }
        let existing = try context.fetch(FetchDescriptor<BodyMetricEntry>())
        let known = Dictionary(existing.compactMap { e in e.healthKitUUID.map { ($0, e) } }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for s in samples {
            if let e = known[s.uuid] {
                if e.sourceName.isEmpty, !s.source.isEmpty { e.sourceName = s.source; changed = true }
            } else {
                context.insert(BodyMetricEntry(kind: s.kind, date: s.date, value: s.value, healthKitUUID: s.uuid, sourceName: s.source)); changed = true
            }
        }
        if changed { try context.save() }
    }
}

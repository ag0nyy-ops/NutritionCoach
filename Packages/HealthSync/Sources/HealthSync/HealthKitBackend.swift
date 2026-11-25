@_exported import HealthSyncCore

#if canImport(HealthKit)
import Foundation
import HealthKit

public extension HealthClient {
    /// The real thing: HealthKit on this device. One shared `HKHealthStore` per app is enough.
    static func live(app: HealthApp, access: HealthAccess? = nil, store: HKHealthStore = HKHealthStore()) -> HealthClient {
        HealthClient(app: app, access: access, backend: HealthKitBackend(store: store))
    }
}

/// `HealthBackend` on top of `HKHealthStore`. Uses only what a free personal team can sign: the HealthKit entitlement, and
/// background delivery if the app turns it on. No clinical records, no iCloud.
public final class HealthKitBackend: HealthBackend, @unchecked Sendable {
    public let store: HKHealthStore

    public init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Types

    /// Nil for an identifier this OS doesn't know (a typo, or a type newer than the device).
    public static func quantityType(_ q: HealthQuantity) -> HKQuantityType? {
        HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: q.identifier))
    }

    public static func unit(_ q: HealthQuantity) -> HKUnit { HKUnit(from: q.unit.rawValue) }

    public static func sampleType(_ t: HealthDataType) -> HKSampleType? {
        switch t {
        case .quantity(let q): quantityType(q)
        case .sleep: HKCategoryType(.sleepAnalysis)
        case .workout: HKObjectType.workoutType()
        }
    }

    // MARK: Metadata and sources

    static func hkMetadata(_ m: [String: String]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (k, v) in m {
            if k == HealthSyncKey.foodName { out[HKMetadataKeyFoodType] = v } else { out[k] = v }
        }
        return out
    }

    static func syncMetadata(_ m: [String: Any]?) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in m ?? [:] {
            guard let s = v as? String else { continue }
            out[k == HKMetadataKeyFoodType ? HealthSyncKey.foodName : k] = s
        }
        return out
    }

    static func source(_ s: HKSample) -> SampleSource {
        SampleSource(bundleID: s.sourceRevision.source.bundleIdentifier, name: s.sourceRevision.source.name)
    }

    static func rangePredicate(_ range: DateInterval?) -> NSPredicate? {
        range.map { HKQuery.predicateForSamples(withStart: $0.start, end: $0.end) }
    }

    // MARK: Authorization

    public func requestAuthorization(_ access: HealthAccess) async throws {
        guard isAvailable else { throw HealthSyncError.unavailable }
        let share = Set(access.share.compactMap(Self.sampleType))
        let read = Set(access.read.compactMap { t -> HKObjectType? in Self.sampleType(t) })
        // Correlation types (food) can't be authorized; saving one needs only its member types.
        try await store.requestAuthorization(toShare: share, read: read)
    }

    public func writeStatus(for type: HealthDataType) -> WriteStatus {
        guard let t = Self.sampleType(type) else { return .denied }
        switch store.authorizationStatus(for: t) {
        case .sharingAuthorized: return .authorized
        case .sharingDenied: return .denied
        default: return .notDetermined
        }
    }

    // MARK: Writes

    func hkSample(_ s: QuantitySample) -> HKQuantitySample? {
        guard let t = Self.quantityType(s.quantity) else { return nil }
        return HKQuantitySample(type: t, quantity: HKQuantity(unit: Self.unit(s.quantity), doubleValue: s.value),
                                start: s.start, end: s.end, metadata: Self.hkMetadata(s.metadata))
    }

    public func save(food: FoodSample) async throws {
        let members = food.members.compactMap(hkSample)
        guard !members.isEmpty else { return }
        let corr = HKCorrelation(type: HKCorrelationType(.food), start: food.start, end: food.end,
                                 objects: Set(members), metadata: Self.hkMetadata(food.metadata))
        try await store.save(corr)
    }

    public func save(quantities: [QuantitySample]) async throws {
        let objects = quantities.compactMap(hkSample)
        guard !objects.isEmpty else { return }
        try await store.save(objects)
    }

    public func save(workout: WorkoutSample) async throws {
        let config = HKWorkoutConfiguration()
        config.activityType = Self.activityType(workout.kind)
        config.locationType = workout.indoor ? .indoor : .outdoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: workout.start)
        if let kcal = workout.activeEnergyKcal {
            // Tagged like the workout, so deleting the workout's entry takes its energy with it.
            let energy = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                          start: workout.start, end: workout.end, metadata: Self.hkMetadata(workout.metadata))
            try await builder.addSamples([energy])
        }
        try await builder.addMetadata(Self.hkMetadata(workout.metadata))
        try await builder.endCollection(at: workout.end)
        _ = try await builder.finishWorkout()
    }

    public func save(sleep: [SleepSample]) async throws {
        let type = HKCategoryType(.sleepAnalysis)
        let objects = sleep.map {
            HKCategorySample(type: type, value: $0.stage.rawValue, start: $0.start, end: $0.end, metadata: Self.hkMetadata($0.metadata))
        }
        guard !objects.isEmpty else { return }
        try await store.save(objects)
    }

    @discardableResult
    public func delete(_ kind: RecordKind, metadataKey key: String, values: [String]) async throws -> Int {
        guard isAvailable, !values.isEmpty else { return 0 }
        let pred = HKQuery.predicateForObjects(withMetadataKey: key, allowedValues: values)
        // Each delete is best effort, like the apps do today: a type this app may not write just deletes nothing.
        func drop(_ t: HKObjectType) async -> Int { (try? await store.deleteObjects(of: t, predicate: pred)) ?? 0 }
        switch kind {
        case .food(let members):
            var n = await drop(HKCorrelationType(.food))
            for q in members { if let t = Self.quantityType(q) { n += await drop(t) } }
            return n
        case .quantity(let q):
            guard let t = Self.quantityType(q) else { return 0 }
            return await drop(t)
        case .workout:
            return await drop(HKObjectType.workoutType()) + drop(HKQuantityType(.activeEnergyBurned))
        case .sleep:
            return await drop(HKCategoryType(.sleepAnalysis))
        }
    }

    // MARK: Reads

    public func quantitySamples(_ quantity: HealthQuantity, in range: DateInterval?, limit: Int?, newestFirst: Bool) async throws -> [QuantitySample] {
        guard isAvailable, let t = Self.quantityType(quantity) else { return [] }
        let unit = Self.unit(quantity)
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: t, predicate: Self.rangePredicate(range))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: newestFirst ? .reverse : .forward)],
                                        limit: limit)
        return try await d.result(for: store).map {
            QuantitySample(id: $0.uuid, quantity: quantity, value: $0.quantity.doubleValue(for: unit), start: $0.startDate, end: $0.endDate,
                           metadata: Self.syncMetadata($0.metadata), source: Self.source($0))
        }
    }

    public func statisticsSum(_ quantity: HealthQuantity, in range: DateInterval) async throws -> Double? {
        guard isAvailable, quantity.isCumulative, let t = Self.quantityType(quantity) else { return nil }
        let pred = HKQuery.predicateForSamples(withStart: range.start, end: range.end)
        let d = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: t, predicate: pred), options: .cumulativeSum)
        do {
            return try await d.result(for: store)?.sumQuantity()?.doubleValue(for: Self.unit(quantity))
        } catch let e as HKError where e.code == .errorNoData {
            return nil
        }
    }

    public func workouts(in range: DateInterval?, limit: Int?) async throws -> [WorkoutSample] {
        guard isAvailable else { return [] }
        let d = HKSampleQueryDescriptor(predicates: [.workout(Self.rangePredicate(range))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: limit)
        let energyType = HKQuantityType(.activeEnergyBurned)
        return try await d.result(for: store).reversed().map { w in
            let indoor = (w.metadata?[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue ?? true
            return WorkoutSample(id: w.uuid, kind: Self.kind(w.workoutActivityType), start: w.startDate, end: w.endDate, indoor: indoor,
                                 activeEnergyKcal: w.statistics(for: energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                                 metadata: Self.syncMetadata(w.metadata), source: Self.source(w))
        }
    }

    public func sleepSamples(in range: DateInterval) async throws -> [SleepSample] {
        guard isAvailable else { return [] }
        let d = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: Self.rangePredicate(range))],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
        return try await d.result(for: store).compactMap { s in
            guard let stage = SleepStage(rawValue: s.value) else { return nil }
            return SleepSample(id: s.uuid, stage: stage, start: s.startDate, end: s.endDate,
                               metadata: Self.syncMetadata(s.metadata), source: Self.source(s))
        }
    }

    // MARK: Changes

    public func changes(of types: Set<HealthDataType>) -> AsyncStream<HealthDataType> {
        let (stream, continuation) = AsyncStream<HealthDataType>.makeStream(bufferingPolicy: .bufferingNewest(16))
        guard isAvailable else { continuation.finish(); return stream }
        var queries: [HKObserverQuery] = []
        for t in types {
            guard let sampleType = Self.sampleType(t) else { continue }
            let q = HKObserverQuery(sampleType: sampleType, predicate: nil) { _, completion, error in
                if error == nil { continuation.yield(t) }
                completion()
            }
            store.execute(q)
            queries.append(q)
        }
        nonisolated(unsafe) let running = queries
        let store = self.store
        continuation.onTermination = { _ in for q in running { store.stop(q) } }
        return stream
    }

    public func enableBackgroundDelivery(for types: Set<HealthDataType>, frequency: UpdateFrequency) async throws {
        guard isAvailable else { return }
        for t in types {
            guard let sampleType = Self.sampleType(t) else { continue }
            try await store.enableBackgroundDelivery(for: sampleType, frequency: Self.frequency(frequency))
        }
    }

    public func disableAllBackgroundDelivery() async throws {
        guard isAvailable else { return }
        try await store.disableAllBackgroundDelivery()
    }

    static func frequency(_ f: UpdateFrequency) -> HKUpdateFrequency {
        switch f {
        case .immediate: .immediate
        case .hourly: .hourly
        case .daily: .daily
        case .weekly: .weekly
        }
    }

    // MARK: Workout kinds

    public static func activityType(_ k: WorkoutKind) -> HKWorkoutActivityType {
        switch k {
        case .traditionalStrength: .traditionalStrengthTraining
        case .functionalStrength: .functionalStrengthTraining
        case .coreTraining: .coreTraining
        case .highIntensityInterval: .highIntensityIntervalTraining
        case .flexibility: .flexibility
        case .cooldown: .cooldown
        case .running: .running
        case .walking: .walking
        case .cycling: .cycling
        case .trackAndField: .trackAndField
        case .wrestling: .wrestling
        case .americanFootball: .americanFootball
        case .other: .other
        }
    }

    public static func kind(_ t: HKWorkoutActivityType) -> WorkoutKind {
        WorkoutKind.allCases.first { activityType($0) == t } ?? .other
    }
}
#endif

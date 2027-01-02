import Foundation
import Synchronization

/// An in-memory Health for unit tests and SwiftUI previews. It follows the HealthKit rules the apps depend on:
///
/// - writes need write permission for each type, granted by `requestAuthorization` (or `grantAll()`)
/// - an app can only delete what it wrote itself (`ownSource`)
/// - a food entry's members also show up in plain quantity reads
/// - reads never fail for a denied type; they just return nothing (set `hideReads` to act that out)
///
/// Unlike HealthKit, `statisticsSum` adds every source without merging overlaps.
public final class MockHealthStore: HealthBackend {
    struct State {
        var available: Bool
        var status: [HealthDataType: WriteStatus] = [:]
        var foods: [FoodSample] = []
        var quantities: [QuantitySample] = []
        var workouts: [WorkoutSample] = []
        var sleep: [SleepSample] = []
        var authorizationRequests: [HealthAccess] = []
        var background: [HealthDataType: UpdateFrequency] = [:]
        var observers: [UUID: (types: Set<HealthDataType>, continuation: AsyncStream<HealthDataType>.Continuation)] = [:]
    }

    /// The source this store's own writes get, as if the app had written them.
    public let ownSource: SampleSource
    /// Types the user turns down when the sheet shows.
    public let deniedWrites: Set<HealthDataType>
    /// Types whose reads return nothing, the way HealthKit hides a denied read.
    public let hideReads: Set<HealthDataType>
    private let state: Mutex<State>

    public init(ownSource: SampleSource = SampleSource(bundleID: "com.jay.Test", name: "Test"),
                available: Bool = true, deniedWrites: Set<HealthDataType> = [], hideReads: Set<HealthDataType> = []) {
        self.ownSource = ownSource
        self.deniedWrites = deniedWrites
        self.hideReads = hideReads
        self.state = Mutex(State(available: available))
    }

    // MARK: Test helpers

    /// Grants write access to every type without showing a sheet.
    public func grantAll(_ types: Set<HealthDataType>) {
        state.withLock { s in for t in types { s.status[t] = deniedWrites.contains(t) ? .denied : .authorized } }
    }

    /// Adds data as if another source wrote it (no permission needed).
    public func seed(_ samples: [QuantitySample], source: SampleSource) {
        let stamped = samples.map { var x = $0; x.source = source; return x }
        state.withLock { $0.quantities += stamped }
        notify(Set(samples.map { HealthDataType.quantity($0.quantity) }))
    }

    public func seed(food: FoodSample, source: SampleSource) {
        var f = food
        f.source = source
        f.members = f.members.map { var m = $0; m.source = source; return m }
        state.withLock { $0.foods.append(f); $0.quantities += f.members }
        notify(Set(f.members.map { HealthDataType.quantity($0.quantity) }))
    }

    public func seed(workouts: [WorkoutSample], source: SampleSource) {
        let stamped = workouts.map { var x = $0; x.source = source; return x }
        state.withLock { $0.workouts += stamped }
        notify([.workout])
    }

    public func seed(sleep: [SleepSample], source: SampleSource) {
        let stamped = sleep.map { var x = $0; x.source = source; return x }
        state.withLock { $0.sleep += stamped }
        notify([.sleep])
    }

    public var authorizationRequests: [HealthAccess] { state.withLock { $0.authorizationRequests } }
    public var backgroundDelivery: [HealthDataType: UpdateFrequency] { state.withLock { $0.background } }
    public var foodEntries: [FoodSample] { state.withLock { $0.foods } }
    public var allQuantities: [QuantitySample] { state.withLock { $0.quantities } }
    public var allWorkouts: [WorkoutSample] { state.withLock { $0.workouts } }
    public var allSleep: [SleepSample] { state.withLock { $0.sleep } }

    public func setAvailable(_ available: Bool) { state.withLock { $0.available = available } }

    // MARK: HealthBackend

    public var isAvailable: Bool { state.withLock { $0.available } }

    public func requestAuthorization(_ access: HealthAccess) async throws {
        try state.withLock { s in
            guard s.available else { throw HealthSyncError.unavailable }
            s.authorizationRequests.append(access)
            for t in access.share where s.status[t] == nil || s.status[t] == .notDetermined {
                s.status[t] = deniedWrites.contains(t) ? .denied : .authorized
            }
        }
    }

    public func writeStatus(for type: HealthDataType) -> WriteStatus {
        state.withLock { $0.status[type] ?? .notDetermined }
    }

    private func requireWrite(_ types: [HealthDataType], _ s: State) throws {
        for t in types where s.status[t] != .authorized { throw HealthSyncError.notAuthorized(t) }
    }

    public func save(food: FoodSample) async throws {
        var f = food
        f.source = ownSource
        f.members = f.members.map { var m = $0; m.source = ownSource; return m }
        try state.withLock { s in
            try requireWrite(f.members.map { HealthDataType.quantity($0.quantity) }, s)
            s.foods.append(f)
            s.quantities += f.members
        }
        notify(Set(f.members.map { HealthDataType.quantity($0.quantity) }))
    }

    public func save(quantities: [QuantitySample]) async throws {
        let stamped = quantities.map { var x = $0; x.source = ownSource; return x }
        try state.withLock { s in
            try requireWrite(stamped.map { HealthDataType.quantity($0.quantity) }, s)
            s.quantities += stamped
        }
        notify(Set(stamped.map { HealthDataType.quantity($0.quantity) }))
    }

    public func save(workout: WorkoutSample) async throws {
        var w = workout
        w.source = ownSource
        try state.withLock { s in
            var needed: [HealthDataType] = [.workout]
            if w.activeEnergyKcal != nil { needed.append(.quantity(.activeEnergy)) }
            try requireWrite(needed, s)
            s.workouts.append(w)
            if let kcal = w.activeEnergyKcal {
                // HKWorkoutBuilder saves the energy as its own samples, linked to the workout.
                s.quantities.append(QuantitySample(quantity: .activeEnergy, value: kcal, start: w.start, end: w.end, metadata: w.metadata, source: ownSource))
            }
        }
        notify(w.activeEnergyKcal == nil ? [.workout] : [.workout, .quantity(.activeEnergy)])
    }

    public func save(sleep: [SleepSample]) async throws {
        let stamped = sleep.map { var x = $0; x.source = ownSource; return x }
        try state.withLock { s in
            try requireWrite([.sleep], s)
            s.sleep += stamped
        }
        notify([.sleep])
    }

    @discardableResult
    public func delete(_ kind: RecordKind, metadataKey key: String, values: [String]) async throws -> Int {
        let wanted = Set(values)
        let own = ownSource
        func hit(_ meta: [String: String], _ src: SampleSource?) -> Bool { src == own && meta[key].map(wanted.contains) == true }
        return state.withLock { s in
            var removed = 0
            func sweep<T>(_ list: inout [T], _ match: (T) -> Bool) {
                let before = list.count
                list.removeAll(where: match)
                removed += before - list.count
            }
            switch kind {
            case .food(let members):
                let doomed = s.foods.filter { hit($0.metadata, $0.source) }
                let memberIDs = Set(doomed.flatMap { $0.members.map(\.id) })
                sweep(&s.foods) { hit($0.metadata, $0.source) }
                sweep(&s.quantities) { memberIDs.contains($0.id) || (members.contains($0.quantity) && hit($0.metadata, $0.source)) }
            case .quantity(let q):
                sweep(&s.quantities) { $0.quantity == q && hit($0.metadata, $0.source) }
            case .workout:
                let gone = s.workouts.filter { hit($0.metadata, $0.source) }
                sweep(&s.workouts) { hit($0.metadata, $0.source) }
                // The workout's own energy samples go with it.
                let tags = Set(gone.compactMap { $0.metadata[key] })
                s.quantities.removeAll { $0.quantity == .activeEnergy && $0.source == own && $0.metadata[key].map(tags.contains) == true }
            case .sleep:
                sweep(&s.sleep) { hit($0.metadata, $0.source) }
            }
            return removed
        }
    }

    public func quantitySamples(_ quantity: HealthQuantity, in range: DateInterval?, limit: Int?, newestFirst: Bool) async throws -> [QuantitySample] {
        guard !hideReads.contains(.quantity(quantity)) else { return [] }
        let all = state.withLock { $0.quantities }
            .filter { $0.quantity == quantity && DayMath.overlaps(start: $0.start, end: $0.end, range: range) }
            .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        let ordered = newestFirst ? Array(all.reversed()) : all
        return limit.map { Array(ordered.prefix($0)) } ?? ordered
    }

    public func statisticsSum(_ quantity: HealthQuantity, in range: DateInterval) async throws -> Double? {
        let s = try await quantitySamples(quantity, in: range, limit: nil, newestFirst: false)
        return s.isEmpty ? nil : s.reduce(0) { $0 + $1.value }
    }

    public func workouts(in range: DateInterval?, limit: Int?) async throws -> [WorkoutSample] {
        guard !hideReads.contains(.workout) else { return [] }
        let all = state.withLock { $0.workouts }
            .filter { DayMath.overlaps(start: $0.start, end: $0.end, range: range) }
            .sorted { $0.start < $1.start }
        return limit.map { Array(all.suffix($0)) } ?? all
    }

    public func sleepSamples(in range: DateInterval) async throws -> [SleepSample] {
        guard !hideReads.contains(.sleep) else { return [] }
        return state.withLock { $0.sleep }
            .filter { DayMath.overlaps(start: $0.start, end: $0.end, range: range) }
            .sorted { $0.start < $1.start }
    }

    public func changes(of types: Set<HealthDataType>) -> AsyncStream<HealthDataType> {
        let (stream, continuation) = AsyncStream<HealthDataType>.makeStream()
        let id = UUID()
        state.withLock { $0.observers[id] = (types, continuation) }
        continuation.onTermination = { [weak self] _ in
            _ = self?.state.withLock { $0.observers.removeValue(forKey: id) }
        }
        return stream
    }

    public func enableBackgroundDelivery(for types: Set<HealthDataType>, frequency: UpdateFrequency) async throws {
        state.withLock { s in for t in types { s.background[t] = frequency } }
    }

    public func disableAllBackgroundDelivery() async throws {
        state.withLock { $0.background = [:] }
    }

    private func notify(_ types: Set<HealthDataType>) {
        let targets = state.withLock { $0.observers.values.map { $0 } }
        for (watched, continuation) in targets {
            for t in types where watched.contains(t) { continuation.yield(t) }
        }
    }
}

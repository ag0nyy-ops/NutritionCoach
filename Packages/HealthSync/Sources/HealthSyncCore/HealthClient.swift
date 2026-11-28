import Foundation

/// The one way an app reads and writes Apple Health. Create one at launch with the app's identity and keep it.
///
/// ```swift
/// let health = HealthClient.live(app: .liquid)          // HealthSync module, on device
/// let health = HealthClient(app: .liquid, backend: MockHealthStore())   // tests and previews
/// ```
///
/// Everything it writes is tagged with the app and an entry ID (see `SourceTag`), and re-saving an entry replaces the old
/// copy. Reads take a `SourceFilter`, so an app can leave out its own entries (imports) or another app's (no double counting).
/// When Health is unavailable every write is skipped and every read returns nothing, so callers never need their own check.
public struct HealthClient: Sendable {
    public let app: HealthApp
    public let access: HealthAccess
    public let backend: any HealthBackend

    public init(app: HealthApp, access: HealthAccess? = nil, backend: any HealthBackend) {
        self.app = app
        self.access = access ?? .standard(for: app)
        self.backend = backend
    }

    public var isAvailable: Bool { backend.isAvailable }

    // MARK: Authorization

    /// Shows the Health sheet for this app's `access`. Ask at the moment it helps (end of onboarding, or when the user turns a
    /// Health feature on), not at first launch. Safe to call again: the sheet only appears for types not answered yet.
    public func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await backend.requestAuthorization(access)
    }

    /// Asks for extra types on top of `access`, for a feature that needs them (for example NutritionCoach's activity card).
    public func requestAuthorization(adding extra: HealthAccess) async throws {
        guard isAvailable else { return }
        try await backend.requestAuthorization(access.union(extra))
    }

    public func canWrite(_ type: HealthDataType) -> Bool {
        isAvailable && backend.writeStatus(for: type) == .authorized
    }

    func tag(_ id: String, extra: [String: String] = [:]) -> [String: String] {
        SourceTag.metadata(app: app, entryID: id, extra: extra)
    }

    // MARK: Food and drink

    /// Saves one food or drink entry, replacing any earlier copy with the same ID. Types this app may not write are left out.
    /// An entry with nothing above zero (after that) is not saved, and any old copy is still removed.
    public func log(_ entry: DietaryEntry) async throws {
        guard isAvailable else { return }
        try await removeEntry(id: entry.id)
        let meta = tag(entry.id.uuidString, extra: [HealthSyncKey.foodName: entry.name])
        let members = entry.savableAmounts
            .filter { canWrite(.quantity($0.key)) }
            .sorted { $0.key.identifier < $1.key.identifier }
            .map { QuantitySample(quantity: $0.key, value: $0.value, start: entry.date, metadata: meta) }
        guard !members.isEmpty else { return }
        try await backend.save(food: FoodSample(start: entry.date, metadata: meta, members: members))
    }

    /// Removes an entry this app logged (its food entry and every sample in it).
    public func removeEntry(id: UUID) async throws {
        guard isAvailable else { return }
        let members = Set(access.share.compactMap { (t: HealthDataType) -> HealthQuantity? in
            guard case .quantity(let q) = t else { return nil }
            return q
        })
        try await backend.delete(.food(members: members), metadataKey: HealthSyncKey.entryID, values: [id.uuidString])
        // Entries written before HealthSync carry only the app's older key.
        try await backend.delete(.food(members: members), metadataKey: app.legacyEntryKey, values: [id.uuidString])
    }

    /// Dietary entries in a range, grouped and de-duplicated. Pass `quantities` to read fewer types (faster).
    public func dietaryEntries(in range: DateInterval, sources: SourceFilter = .all,
                               quantities: [HealthQuantity]? = nil) async throws -> [DietaryReading] {
        guard isAvailable else { return [] }
        let types = quantities ?? dietaryTypes
        let samples = try await withThrowingTaskGroup(of: [QuantitySample].self) { group in
            for q in types {
                group.addTask { try await backend.quantitySamples(q, in: range, limit: nil, newestFirst: false) }
            }
            var all: [QuantitySample] = []
            for try await part in group { all += part }
            return all
        }
        return Dedupe.dietaryEntries(samples.filter { sources.includes($0.origin, reader: app) })
    }

    /// The dietary types this app reads or writes.
    public var dietaryTypes: [HealthQuantity] {
        access.all.compactMap { t -> HealthQuantity? in
            guard case .quantity(let q) = t, q.identifier.contains("Dietary") else { return nil }
            return q
        }
        .sorted { $0.identifier < $1.identifier }
    }

    /// Energy and macros eaten in a range (each entry once).
    public func macros(in range: DateInterval, sources: SourceFilter = .all) async throws -> Macros {
        let entries = try await dietaryEntries(in: range, sources: sources, quantities: HealthQuantity.macros)
        return entries.reduce(.zero) { $0 + $1.macros }
    }

    /// The day's total of one dietary type, in its unit (mL of water, mg of caffeine...). Each entry counts once.
    public func dietaryTotal(_ q: HealthQuantity, on day: Date, sources: SourceFilter = .all, calendar: Calendar = .current) async throws -> Double {
        try await total(q, in: DayMath.day(containing: day, calendar: calendar), sources: sources)
    }

    /// Sum of a cumulative type over a range, counting each tagged entry once.
    ///
    /// With `.all` sources and a non-dietary type (steps, active energy, exercise minutes) this uses HealthKit's own sum, which
    /// merges iPhone and Watch. With any other filter the samples are summed here, which can't merge overlapping devices,
    /// so prefer `.all` for activity.
    public func total(_ q: HealthQuantity, in range: DateInterval, sources: SourceFilter = .all) async throws -> Double {
        guard isAvailable else { return 0 }
        if sources == .all, !q.identifier.contains("Dietary") {
            return try await backend.statisticsSum(q, in: range) ?? 0
        }
        let samples = try await backend.quantitySamples(q, in: range, limit: nil, newestFirst: false)
            .filter { sources.includes($0.origin, reader: app) }
        return Dedupe.uniqueByEntry(samples).reduce(0) { $0 + $1.value }
    }

    /// Caffeine logged since a moment, as separate doses (for a caffeine curve). By default only what other apps logged.
    public func caffeineDoses(since: Date, sources: SourceFilter = .excludingOwn) async throws -> [QuantitySample] {
        guard isAvailable else { return [] }
        let samples = try await backend.quantitySamples(.caffeine, in: DateInterval(start: since, end: .distantFuture),
                                                        limit: nil, newestFirst: false)
        return Dedupe.uniqueByEntry(samples.filter { sources.includes($0.origin, reader: app) && $0.value > 0 })
    }

    // MARK: Body mass

    /// Saves a weigh-in and returns its entry ID. Pass the ID of an earlier weigh-in to replace it.
    @discardableResult
    public func saveBodyMass(kg: Double, at date: Date, id: UUID = UUID()) async throws -> UUID {
        guard isAvailable, kg.isFinite, kg > 0 else { return id }
        try await backend.delete(.quantity(.bodyMass), metadataKey: HealthSyncKey.entryID, values: [id.uuidString])
        guard canWrite(.quantity(.bodyMass)) else { return id }
        try await backend.save(quantities: [QuantitySample(quantity: .bodyMass, value: kg, start: date, metadata: tag(id.uuidString))])
        return id
    }

    public func removeBodyMass(id: UUID) async throws {
        guard isAvailable else { return }
        try await backend.delete(.quantity(.bodyMass), metadataKey: HealthSyncKey.entryID, values: [id.uuidString])
    }

    /// The newest weigh-in from anyone (a scale, NutritionCoach, the workout app), unless filtered.
    public func latestBodyMass(sources: SourceFilter = .all) async throws -> QuantitySample? {
        try await latest(.bodyMass, sources: sources)
    }

    /// Weigh-ins in a range, oldest first, each entry once.
    public func bodyMass(in range: DateInterval?, sources: SourceFilter = .all) async throws -> [QuantitySample] {
        try await samples(.bodyMass, in: range, sources: sources)
    }

    // MARK: Any quantity

    /// Samples of any type, oldest first, filtered and de-duplicated by entry.
    public func samples(_ q: HealthQuantity, in range: DateInterval?, sources: SourceFilter = .all) async throws -> [QuantitySample] {
        guard isAvailable else { return [] }
        let all = try await backend.quantitySamples(q, in: range, limit: nil, newestFirst: false)
        return Dedupe.uniqueByEntry(all.filter { sources.includes($0.origin, reader: app) })
    }

    public func latest(_ q: HealthQuantity, sources: SourceFilter = .all) async throws -> QuantitySample? {
        guard isAvailable else { return nil }
        // Ask for a few in case the newest ones are filtered out.
        let recent = try await backend.quantitySamples(q, in: nil, limit: sources == .all ? 1 : 25, newestFirst: true)
        return recent.first { sources.includes($0.origin, reader: app) }
    }

    /// One value per day (sum for cumulative types, mean for discrete ones like HRV and resting heart rate), oldest first.
    /// Days with no samples are left out.
    public func daily(_ q: HealthQuantity, days: Int, endingOn end: Date, sources: SourceFilter = .all,
                      calendar: Calendar = .current) async throws -> [DayValue] {
        let range = DayMath.lastDays(days, endingOn: end, calendar: calendar)
        let s = try await samples(q, in: range, sources: sources).filter { $0.start >= range.start && $0.start < range.end }
        return DayMath.daily(s, quantity: q, calendar: calendar)
    }

    // MARK: Activity

    /// Active energy burned in a range, merged across iPhone and Watch by HealthKit.
    public func activeEnergy(in range: DateInterval) async throws -> Double {
        try await total(.activeEnergy, in: range, sources: .all)
    }

    // MARK: Workouts

    /// Saves a finished workout, replacing an earlier copy with the same ID. Workouts shorter than a minute are stretched to one,
    /// which HealthKit needs.
    public func save(_ workout: WorkoutRecord) async throws {
        guard isAvailable else { return }
        try await removeWorkout(id: workout.id)
        guard canWrite(.workout) else { throw HealthSyncError.notAuthorized(.workout) }
        var extra: [String: String] = [:]
        if let t = workout.title, !t.isEmpty { extra[HealthSyncKey.title] = t }
        let energy = workout.activeEnergyKcal.flatMap { $0.isFinite && $0 > 0 && canWrite(.quantity(.activeEnergy)) ? $0 : nil }
        try await backend.save(workout: WorkoutSample(
            kind: workout.kind, start: workout.start, end: max(workout.end, workout.start.addingTimeInterval(60)),
            indoor: workout.indoor, activeEnergyKcal: energy, metadata: tag(workout.id.uuidString, extra: extra)))
    }

    public func removeWorkout(id: UUID) async throws {
        guard isAvailable else { return }
        try await backend.delete(.workout, metadataKey: HealthSyncKey.entryID, values: [id.uuidString])
    }

    /// Workouts in a range, oldest first. Each tagged workout once.
    public func workouts(in range: DateInterval?, sources: SourceFilter = .all) async throws -> [WorkoutSample] {
        guard isAvailable else { return [] }
        let all = try await backend.workouts(in: range, limit: nil)
        return Dedupe.uniqueWorkouts(all.filter { sources.includes($0.origin, reader: app) })
    }

    // MARK: Sleep

    /// Raw sleep samples in a range, filtered.
    public func sleepSamples(in range: DateInterval, sources: SourceFilter = .all) async throws -> [SleepSample] {
        guard isAvailable else { return [] }
        return try await backend.sleepSamples(in: range).filter { sources.includes($0.origin, reader: app) }
    }

    /// The night that ended on `morning`'s day (6 pm the evening before up to noon), merged across sources.
    public func lastNight(endingOn morning: Date = .now, sources: SourceFilter = .all, calendar: Calendar = .current) async throws -> SleepSummary? {
        let window = SleepMath.nightWindow(endingOn: morning, calendar: calendar)
        guard window.duration > 0 else { return nil }
        return SleepMath.summary(try await sleepSamples(in: window, sources: sources))
    }

    /// Saves one night's segments as one entry (for example the smart alarm's own in-bed record). Replaces an earlier copy.
    public func saveSleep(_ segments: [SleepSegment], id: UUID = UUID()) async throws {
        guard isAvailable else { return }
        try await backend.delete(.sleep, metadataKey: HealthSyncKey.entryID, values: [id.uuidString])
        guard canWrite(.sleep) else { throw HealthSyncError.notAuthorized(.sleep) }
        let meta = tag(id.uuidString)
        let samples = segments.filter { $0.end > $0.start }.map { SleepSample(stage: $0.stage, start: $0.start, end: $0.end, metadata: meta) }
        guard !samples.isEmpty else { return }
        try await backend.save(sleep: samples)
    }

    // MARK: Changes

    /// New data notifications while the app runs, for the types in `access.read` unless given.
    public func changes(of types: Set<HealthDataType>? = nil) -> AsyncStream<HealthDataType> {
        guard isAvailable else { return AsyncStream { $0.finish() } }
        return backend.changes(of: types ?? access.read)
    }

    /// Lets Health wake the app when these types change. Register `changes(of:)` again at every launch (an observer query has
    /// to exist when the app is woken), and keep the work short: the system gives a few seconds.
    public func enableBackgroundDelivery(for types: Set<HealthDataType>, frequency: UpdateFrequency = .hourly) async throws {
        guard isAvailable else { return }
        try await backend.enableBackgroundDelivery(for: types, frequency: frequency)
    }
}

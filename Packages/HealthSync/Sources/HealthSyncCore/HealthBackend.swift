import Foundation

/// The storage under `HealthClient`: `HealthKitBackend` on a device, `MockHealthStore` in tests and previews.
///
/// It is deliberately thin. It saves, deletes and fetches what it's given and knows nothing about apps, tags or
/// de-duplication; `HealthClient` does all of that, so the logic is the same (and tested) on both backends.
///
/// Ranges are inclusive of anything that overlaps them, like `HKQuery.predicateForSamples(withStart:end:)`.
public protocol HealthBackend: Sendable {
    /// False on iPad without Health, on a Mac, and in some managed setups. Every call should be skipped then.
    var isAvailable: Bool { get }

    /// Shows the system Health sheet for anything in `access` not answered yet. Returns when the sheet is dismissed.
    func requestAuthorization(_ access: HealthAccess) async throws
    func writeStatus(for type: HealthDataType) -> WriteStatus

    func save(food: FoodSample) async throws
    func save(quantities: [QuantitySample]) async throws
    func save(workout: WorkoutSample) async throws
    func save(sleep: [SleepSample]) async throws

    /// Deletes this app's objects of `kind` whose metadata `key` has one of `values`. Returns how many objects went.
    /// (HealthKit only ever lets an app delete what that app wrote.)
    @discardableResult
    func delete(_ kind: RecordKind, metadataKey key: String, values: [String]) async throws -> Int

    func quantitySamples(_ quantity: HealthQuantity, in range: DateInterval?, limit: Int?, newestFirst: Bool) async throws -> [QuantitySample]
    /// HealthKit's own cumulative sum over every source, which merges overlapping iPhone and Watch samples by source priority.
    /// Nil when there is no data (or read access was denied, which looks the same).
    func statisticsSum(_ quantity: HealthQuantity, in range: DateInterval) async throws -> Double?
    func workouts(in range: DateInterval?, limit: Int?) async throws -> [WorkoutSample]
    func sleepSamples(in range: DateInterval) async throws -> [SleepSample]

    /// Yields a type each time Health tells the app that type changed (`HKObserverQuery`). Finishes when the consumer stops iterating.
    func changes(of types: Set<HealthDataType>) -> AsyncStream<HealthDataType>
    /// Lets HealthKit wake the app in the background when one of these types gets new data. Needs the background-delivery entitlement.
    func enableBackgroundDelivery(for types: Set<HealthDataType>, frequency: UpdateFrequency) async throws
    func disableAllBackgroundDelivery() async throws
}

#if canImport(HealthKit)
import Foundation
import HealthKit

/// Runs your code when Health gets new data of some types, also when HealthKit wakes the app in the background.
///
/// Unlike `HealthClient.changes(of:)`, this waits for your handler to finish before telling HealthKit the update was handled,
/// which is what background delivery needs. Start it once, as early as possible at every launch (the `App` initializer or
/// `application(_:didFinishLaunchingWithOptions:)`): when HealthKit wakes the app, the observer query has to exist again.
///
/// ```swift
/// // App init
/// HealthBackgroundObserver.shared.start(client: health, types: [.quantity(.bodyMass)]) { type in
///     await WeightImporter.run()          // keep it short: the system gives a few seconds
/// }
/// ```
///
/// Needs the `com.apple.developer.healthkit.background-delivery` entitlement (Xcode: HealthKit capability, tick
/// Background Delivery). It comes with HealthKit on a free personal team, but check it signs on the Mac.
public final class HealthBackgroundObserver: @unchecked Sendable {
    public static let shared = HealthBackgroundObserver()

    private let lock = NSLock()
    private var queries: [HKObserverQuery] = []
    private var store: HKHealthStore?

    public init() {}

    /// Starts observing and turns background delivery on for `types`. Calling it again replaces the earlier set.
    public func start(client: HealthClient, types: Set<HealthDataType>, frequency: UpdateFrequency = .hourly,
                      handler: @escaping @Sendable (HealthDataType) async -> Void) {
        guard client.isAvailable, let backend = client.backend as? HealthKitBackend else { return }
        stop()
        let store = backend.store
        var started: [HKObserverQuery] = []
        for t in types {
            guard let sampleType = HealthKitBackend.sampleType(t) else { continue }
            let q = HKObserverQuery(sampleType: sampleType, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                nonisolated(unsafe) let done = completion
                Task {
                    await handler(t)
                    done()
                }
            }
            store.execute(q)
            started.append(q)
        }
        lock.withLock {
            self.queries = started
            self.store = store
        }
        Task { try? await client.enableBackgroundDelivery(for: types, frequency: frequency) }
    }

    public func stop() {
        let (old, store) = lock.withLock { () -> ([HKObserverQuery], HKHealthStore?) in
            defer { queries = [] }
            return (queries, self.store)
        }
        for q in old { store?.stop(q) }
    }
}
#endif

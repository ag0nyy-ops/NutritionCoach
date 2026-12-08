import Foundation
import HealthKit
import WatchConnectivity
import WatchKit
import WidgetKit
import NutritionCore
import NutritionShared

@MainActor @Observable final class WatchModel: NSObject {
    private(set) var snapshot = WidgetSnapshotStore.load()
    private let health = HKHealthStore()
    private static let weight = HKQuantityType(.bodyMass)

    var unit: WeightUnit { snapshot?.unit ?? .lb }

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func take(_ new: WidgetSnapshot) {
        snapshot = new
        WidgetSnapshotStore.save(new)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The phone does the logging; the watch's own total moves right away.
    func quickAdd(_ kcal: Double) {
        let add = WatchQuickAdd(kcal: kcal, date: .now)
        guard add.isSensible, let data = try? JSONEncoder().encode(add) else { return }
        WCSession.default.transferUserInfo([WatchKeys.quickAdd: data])
        var s = (snapshot ?? WidgetSnapshot()).asOf(.now)
        s.eatenKcal += kcal
        s.updated = .now
        take(s)
        WKInterfaceDevice.current().play(.success)
    }

    /// The newest weigh-in in Health (in your unit), to start the crown from.
    func latestWeight() async -> Double? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        try? await health.requestAuthorization(toShare: [Self.weight], read: [Self.weight])
        let d = HKSampleQueryDescriptor(predicates: [.quantitySample(type: Self.weight)],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        let kg = (try? await d.result(for: health))?.first?.quantity.doubleValue(for: .gramUnit(with: .kilo)) ?? snapshot?.trendKg
        return kg.map { unit.fromKg($0) }
    }

    /// Saved to Health; the phone app picks it up from there.
    func logWeight(_ value: Double) async -> Bool {
        let sample = HKQuantitySample(type: Self.weight, quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: unit.toKg(value)),
                                      start: .now, end: .now)
        let saved = (try? await health.save(sample)) != nil
        WKInterfaceDevice.current().play(saved ? .success : .failure)
        return saved
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        guard let data = session.receivedApplicationContext[WatchKeys.snapshot] as? Data else { return }
        Task { @MainActor in if let s = WidgetSnapshotStore.decode(data), s.updated >= (self.snapshot?.updated ?? .distantPast) { self.take(s) } }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context[WatchKeys.snapshot] as? Data else { return }
        Task { @MainActor in if let s = WidgetSnapshotStore.decode(data) { self.take(s) } }
    }
}

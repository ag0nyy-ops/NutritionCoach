import Foundation
import SwiftData
import WatchConnectivity
import NutritionCore
import NutritionModels

/// The phone's end of the watch link: sends the widget snapshot, and logs calories typed on the watch.
final class PhoneWatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = PhoneWatchLink()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ snapshot: WidgetSnapshot) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isWatchAppInstalled,
              let data = WidgetSnapshotStore.encode(snapshot) else { return }
        try? WCSession.default.updateApplicationContext([WatchKeys.snapshot: data])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchKeys.quickAdd] as? Data,
              let add = try? JSONDecoder().decode(WatchQuickAdd.self, from: data), add.isSensible else { return }
        Task { @MainActor in
            guard case .success(let container) = AppData.container else { return }
            let context = container.mainContext
            _ = FoodRepository.quickAdd(Nutrition(kcal: add.kcal, protein: 0, carbs: 0, fat: 0),
                                        meal: FoodRepository.defaultMeal(), day: add.date, context: context)
            WidgetSnapshotWriter.write(context: context)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        if let last = WidgetSnapshotStore.load() { send(last) }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
}

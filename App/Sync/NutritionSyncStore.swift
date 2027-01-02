import Foundation
import SwiftData
import PeerSync
import NutritionModels

// Shared by the iPhone app and the Mac app: the bridge between PeerSync (the network) and NutritionSync (the records).

@MainActor
final class NutritionSyncStore: SyncStore {
    private let sync: NutritionSync
    private let afterApply: () -> Void

    init(context: ModelContext, hooks: NutritionSync.Hooks = .init(), afterApply: @escaping () -> Void = {}) {
        sync = NutritionSync(context: context, hooks: hooks)
        self.afterApply = afterApply
    }

    func syncItems() throws -> [String: Data] { try sync.items() }

    func applySync(upserts: [SyncItem], deletes: [String]) throws {
        try sync.apply(upserts: Dictionary(upserts.map { ($0.key, $0.payload) }, uniquingKeysWith: { _, last in last }), deletes: deletes)
        afterApply()
    }
}

enum NutritionSyncConfig {
    /// The service types must match NSBonjourServices in both apps' Info.plist. The pairing key lives in standard defaults, not the
    /// App Group, so widgets never see it.
    static var config: SyncConfig {
        SyncConfig(app: "nutrition", serviceType: "_nutritionsync._tcp", pairServiceType: "_nutritionpair._tcp", defaults: .standard)
    }
}

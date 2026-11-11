import SwiftData
import NutritionModels

@MainActor enum DataActions {
    /// Deletes a weigh-in locally and, if we wrote it to Health, there too. Health refuses samples other apps wrote,
    /// so those return on the next import (they belong to the scale app; delete them there).
    static func delete(_ e: WeightEntry, context: ModelContext) {
        if let id = e.healthKitUUID, SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled) {
            Task { try? await HealthWeightStore().delete(uuid: id) }
        }
        context.delete(e)
        try? context.save()
        Task { await AppRefresh.weightsChanged(context) }
    }
}

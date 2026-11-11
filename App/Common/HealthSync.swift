import SwiftData
import NutritionModels

@MainActor enum HealthSync {
    /// Imports new Health weight (and body-composition) samples when Health is connected.
    /// Re-requests authorization first: that's a silent no-op unless a new data type was added since last time.
    /// full-history query each foreground (deduped by sample UUID); add an anchored query if it gets slow.
    @discardableResult
    static func run(context: ModelContext) async -> Int {
        guard SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled) else { return 0 }
        let health = HealthWeightStore()        // never asks for permission by itself: Settings > Apple Health > Review Access does
        let n = (try? await WeightLog.importFromHealth(context: context, health: health)) ?? 0
        HealthImportModel.shared.start(context: context)        // nutrition history: first pass imports everything, later passes the last few days
        await AppRefresh.weightsChanged(context)
        return n
    }
}

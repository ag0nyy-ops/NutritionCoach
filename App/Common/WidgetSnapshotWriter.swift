import Foundation
import SwiftData
import WidgetKit
import NutritionCore
import NutritionModels

/// Writes what the widgets show into the App Group container, then asks WidgetKit to reload each widget kind. Called when food, weigh-ins,
/// body readings or targets change, and when the app goes to the background. The widget extension only reads the file.
@MainActor enum WidgetSnapshotWriter {
    static func write(context: ModelContext) {
        let cal = Calendar.current, today = cal.startOfDay(for: .now)
        var s = WidgetSnapshot()
        s.unit = TrendSettings.unit

        let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == today }))) ?? []
        let eaten = entries.totals
        s.eatenKcal = eaten.kcal; s.eatenProtein = eaten.protein; s.eatenCarbs = eaten.carbs; s.eatenFat = eaten.fat
        let targets = (try? context.fetch(FetchDescriptor<DailyTarget>(sortBy: [SortDescriptor(\.effectiveFrom)]))) ?? []
        if let t = targets.current(on: today) { s.targetKcal = t.kcal; s.targetProtein = t.protein; s.targetCarbs = t.carbs; s.targetFat = t.fat }

        let weights = (try? context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let trend = TrendWeight.compute(weights.map { WeighIn(date: $0.date, kg: $0.kg) }, config: TrendSettings.config(), through: .now)
        s.trendKg = trend.last?.trendKg; s.rateKgPerWeek = TrendWeight.weeklyRateKg(trend); s.lastWeighIn = weights.last?.date
        s.weightSeriesKg = trend.suffix(30).map(\.trendKg)

        if let r = ExpenditureModel.shared.latest, let e = r.smoothed { s.expenditureKcal = e; s.expenditureConfidence = r.state == .adaptive ? r.confidence.level.title : nil }

        let metrics = (try? context.fetch(FetchDescriptor<BodyMetricEntry>(sortBy: [SortDescriptor(\.date)]))) ?? []
        func body(_ kind: BodyMetric, _ spec: MetricSpec) -> (last: Double?, change: Double?, series: [Double]) {
            let rows = metrics.filter { $0.kind == kind }
            guard !rows.isEmpty else { return (nil, nil, []) }
            let series = MetricSeries(values: rows.map { ($0.date, $0.value) }, config: spec.trendConfig(TrendPrefs().config))
            return (series.latest?.trendKg, TrendWeight.change(series.all, days: 90)?.kg, series.all.suffix(30).map(\.trendKg))
        }
        let fat = body(.bodyFat, MetricSpec(kind: .bodyFat)), lean = body(.leanMass, MetricSpec(kind: .leanMass))
        s.bodyFatPercent = fat.last; s.bodyFatChange90d = fat.change; s.bodyFatSeries = fat.series
        s.leanKg = lean.last; s.leanChange90dKg = lean.change; s.leanSeries = lean.series

        WidgetSnapshotStore.save(s)
        PhoneWatchLink.shared.send(s)
        for kind in WidgetKinds.all { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        for kind in ControlKinds.withValues { ControlCenter.shared.reloadControls(ofKind: kind) }
    }
}

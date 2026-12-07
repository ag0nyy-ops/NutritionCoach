import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// One plain-English line plus weigh-in consistency.
struct InsightsCard: View {
    let series: WeightSeries
    let weighInDays: [Date]
    let unit: WeightUnit
    let goal: (kind: GoalKind, kg: Double)?

    /// Weigh-ins in the last 30 days, as a plain count. (No streaks: nothing here counts anything you "broke".)
    private var last30: Int {
        let cal = Calendar.current, today = cal.startOfDay(for: .now)
        guard let from = cal.date(byAdding: .day, value: -29, to: today) else { return 0 }
        return Set(weighInDays.map { cal.startOfDay(for: $0) }).filter { $0 >= from && $0 <= today }.count
    }

    var body: some View {
        let c = TrendInsights.consistency(days: weighInDays, today: .now)
        VStack(alignment: .leading, spacing: 12) {
            Label("Insights", systemImage: "lightbulb.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.purple)
            Text(TrendInsights.sentence(points: series.all, goal: goal, unit: unit, now: .now))
                .font(.system(.title3, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 8) {
                stat("Days logged, last 7", "\(c.last7)", of: " of 7")
                stat("Days logged, last 30", "\(last30)", of: " of 30")
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ label: String, _ value: String, of suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(Theme.Typography.metric).lineLimit(1).minimumScaleFactor(0.6)
                Text(suffix).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

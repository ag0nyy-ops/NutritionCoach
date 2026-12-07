import SwiftUI
import Charts
import NutritionCore
import NutritionModels
import HealthDesign

/// Summary's Highlights, the way the Health app writes them: a sentence about how something is going, and a small picture of it underneath.
/// Built only from what was logged. Today is still in progress, so every window ends yesterday. A highlight without enough data is left out,
/// and with none to show the whole section is gone (no empty "not enough data" card).
struct SummaryHighlights: View {
    let entries: [LogEntry]
    let targets: [DailyTarget]

    private let calendar = Calendar.current
    /// A week needs at least this many logged days before it is compared or counted, so one stray entry can't make a highlight.
    private let minDays = 3

    var body: some View {
        let cutoff = day(14)
        let byDay = Dictionary(grouping: entries.filter { $0.day >= cutoff }, by: \.day).mapValues { $0.totals }
        let calories = caloriesComparison(byDay)
        let protein = proteinDays(byDay)
        if calories != nil || protein != nil {
            VStack(alignment: .leading, spacing: Theme.Spacing.cardGap) {
                Text("Highlights").font(Theme.Typography.sectionTitle).accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Theme.Spacing.md).padding(.top, Theme.Spacing.xs)
                if let calories { caloriesCard(calories) }
                if let protein { proteinCard(protein) }
            }
        }
    }

    // MARK: data

    /// The start of the day `n` days before today.
    private func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: .now)) ?? .now }

    private struct Comparison { let recent: Double, prior: Double }

    /// Average calories on logged days: the last 7 full days against the 7 before them.
    private func caloriesComparison(_ byDay: [Date: Nutrition]) -> Comparison? {
        let recent = (1...7).compactMap { byDay[day($0)]?.kcal }.filter { $0 > 0 }
        let prior = (8...14).compactMap { byDay[day($0)]?.kcal }.filter { $0 > 0 }
        guard recent.count >= minDays, prior.count >= minDays else { return nil }
        return Comparison(recent: recent.reduce(0, +) / Double(recent.count), prior: prior.reduce(0, +) / Double(prior.count))
    }

    private struct ProteinDay: Identifiable { let date: Date, grams: Double, target: Double; var id: Date { date }; var hit: Bool { grams >= target } }

    /// The last 7 full days that have both food logged and a protein target.
    private func proteinDays(_ byDay: [Date: Nutrition]) -> [ProteinDay]? {
        let days = (1...7).reversed().compactMap { offset -> ProteinDay? in
            let d = day(offset)
            guard let eaten = byDay[d], eaten.kcal > 0, let t = targets.current(on: d), t.protein > 0 else { return nil }
            return ProteinDay(date: d, grams: eaten.protein, target: t.protein)
        }
        return days.count >= minDays ? days : nil
    }

    // MARK: cards

    private func caloriesCard(_ c: Comparison) -> some View {
        let diff = c.recent - c.prior
        let sentence = abs(diff) < 50
            ? "Over the last 7 days you averaged \(NumFmt.grouped(c.recent)) calories a day, about the same as the week before."
            : "Over the last 7 days you averaged \(NumFmt.grouped(c.recent)) calories a day, \(NumFmt.grouped(abs(diff))) \(diff < 0 ? "fewer" : "more") than the week before."
        let top = max(c.recent, c.prior)
        return highlightCard(title: "Calories", symbol: "flame.fill", tint: .calories, sentence: sentence) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                comparisonBar("Last 7 Days", c.recent, top, .calories)
                comparisonBar("Week Before", c.prior, top, Color(.systemGray3))
            }
        }
    }

    /// Health's comparison bar: the value, a bar scaled against the larger of the two, the period under it.
    private func comparisonBar(_ title: String, _ value: Double, _ top: Double, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(NumFmt.grouped(value)).metricValue(Theme.Typography.metricSmall)
                Text("kcal/day").font(Theme.Typography.unit).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            GeometryReader { geo in
                Capsule().fill(tint).frame(width: top > 0 ? max(10, geo.size.width * value / top) : 0)
            }
            .frame(height: 10)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(NumFmt.grouped(value)) calories a day")
    }

    private func proteinCard(_ days: [ProteinDay]) -> some View {
        let hits = days.filter(\.hit).count
        let sentence = hits == days.count
            ? "You reached your protein target on every logged day this week."
            : "You reached your protein target on \(hits) of the last \(days.count) days you logged."
        return highlightCard(title: "Protein", symbol: "fork.knife", tint: .protein, sentence: sentence) {
            Chart {
                ForEach(days) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Protein", d.grams), width: .ratio(0.55))
                        .foregroundStyle(Color.protein.opacity(d.hit ? 1 : 0.35))
                        .cornerRadius(3)
                }
                if let target = days.last?.target {
                    RuleMark(y: .value("Target", target))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) }
            }
            .chartYAxis(.hidden)
            .frame(height: 90)
            .accessibilityLabel("Protein for the last \(days.count) logged days, \(hits) at or above target")
        }
    }

    /// The highlight card: the metric's symbol and name in its colour, the sentence, then the picture.
    private func highlightCard<Picture: View>(title: String, symbol: String, tint: Color, sentence: String, @ViewBuilder picture: () -> Picture) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label(title, systemImage: symbol).font(Theme.Typography.category).foregroundStyle(tint)
            Text(sentence).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            picture()
        }
        .healthCard()
    }
}

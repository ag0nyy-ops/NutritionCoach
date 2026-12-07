import SwiftUI
import SwiftData
import Charts
import NutritionCore
import NutritionModels
import HealthDesign

/// Behind the Summary rings: one metric at a time, for today (by meal) or the last 7 days (chart and per-day list).
struct NutritionRingsDetailScreen: View {
    @State var metric: RingMetric
    @State private var span = Span.day
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    private var cal: Calendar { .current }
    private var today: Date { cal.startOfDay(for: .now) }

    enum Span: String, CaseIterable { case day = "Day", week = "Week" }
    struct DayValue: Identifiable { let id: Date; let value: Double; let target: Double? }

    init(metric: RingMetric) { _metric = State(initialValue: metric) }

    private var todays: [LogEntry] { entries.filter { $0.day == today } }
    private var week: [DayValue] {
        (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            let rows = entries.filter { $0.day == d }
            return DayValue(id: d, value: metric.value(rows.totals), target: metric.target(targets.current(on: d)))
        }
    }

    var body: some View {
        List {
            Section {
                // Health's detail pages lead with the time range; the metric switch sits under it
                Picker("Span", selection: $span) { ForEach(Span.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                Picker("Metric", selection: $metric) { ForEach(RingMetric.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            if span == .day { daySections } else { weekSections }
            Section {
                NavigationLink { CaloriesDetailScreen() } label: { Label("Calorie History", systemImage: "chart.bar") }
                NavigationLink { NutritionDayScreen(day: today) } label: { Label("All Nutrients Today", systemImage: "list.bullet") }
            }
        }
        .animation(.smooth, value: metric)
        .navigationTitle(metric.title).navigationBarTitleDisplayMode(.inline)
        .tint(metric.color)
    }

    // MARK: day

    @ViewBuilder private var daySections: some View {
        let v = metric.value(todays.totals), t = metric.target(targets.current(on: today))
        Section {
            VStack(alignment: .leading, spacing: 10) {
                // Health's summary header: caption, the number in rounded type with its unit in gray, the date
                summaryHeader(caption: "TOTAL", value: v, date: "Today")
                if let t, t > 0 {
                    ProgressView(value: min(1, v / t)).tint(metric.color)
                    Text(v > t ? "\(NumFmt.grouped(v - t)) \(metric.unit) over your \(NumFmt.grouped(t)) target" : "\(NumFmt.grouped(t - v)) \(metric.unit) left of \(NumFmt.grouped(t))")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.vertical, 4)
        } header: { Text("Today") }
        Section("By Meal") {
            ForEach(Meal.allCases, id: \.self) { m in
                let rows = todays.filter { $0.meal == m }, mv = metric.value(rows.totals)
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.name)
                        Text(rows.isEmpty ? "Not logged" : "\(rows.count) \(rows.count == 1 ? "item" : "items")").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(rows.isEmpty ? "—" : "\(NumFmt.grouped(mv)) \(metric.unit)").font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(rows.isEmpty ? .secondary : .primary)
                    if v > 0, !rows.isEmpty { Text("\(Int((mv / v * 100).rounded()))%").font(.footnote).foregroundStyle(.secondary).frame(width: 40, alignment: .trailing) }
                }
            }
        }
        if metric != .calories { macroShare }
    }

    /// Where this macro sits in the day's calories.
    @ViewBuilder private var macroShare: some View {
        let n = todays.totals
        let kcal = (protein: n.protein * 4, carbs: n.carbs * 4, fat: n.fat * 9)
        let total = max(1, kcal.protein + kcal.carbs + kcal.fat)
        Section {
            ForEach([RingMetric.protein, .carbs, .fat]) { m in
                let k = m == .protein ? kcal.protein : (m == .carbs ? kcal.carbs : kcal.fat)
                LabeledContent(m.title) { Text("\(Int((k / total * 100).rounded()))% of macro calories").foregroundStyle(m.color).monospacedDigit() }
            }
        } header: { Text("Calorie Split Today") }
    }

    /// "TOTAL / 1,482 kcal / Today": the layout every Health detail page opens with.
    private func summaryHeader(caption: String, value: Double, date: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(NumFmt.grouped(value)).metricValue(Theme.Typography.metricHero)
                Text(metric.unit).font(.system(.title3, design: .rounded, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Text(date).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: week

    @ViewBuilder private var weekSections: some View {
        let days = week
        let logged = days.filter { $0.value > 0 }
        let avg = logged.isEmpty ? 0 : logged.reduce(0) { $0 + $1.value } / Double(logged.count)
        let target = days.last?.target
        Section {
            VStack(alignment: .leading, spacing: 8) {
                summaryHeader(caption: "DAILY AVERAGE", value: avg,
                              date: "\(days.first!.id.formatted(.dateTime.month(.abbreviated).day()))–\(days.last!.id.formatted(.dateTime.month(.abbreviated).day()))")
                Chart {
                    ForEach(days) { d in
                        BarMark(x: .value("Day", d.id, unit: .day), y: .value(metric.title, d.value)).foregroundStyle(metric.color).cornerRadius(3)
                    }
                    if let target { RuleMark(y: .value("Target", target)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .annotation(position: .top, alignment: .trailing) { Text("Target \(NumFmt.grouped(target))").font(.caption2).foregroundStyle(.secondary) } }
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 190)
            }
            .padding(.vertical, 4)
        } header: { Text("Last 7 Days") }
        Section("By Day") {
            ForEach(days.reversed()) { d in
                LabeledContent(d.id.formatted(.dateTime.weekday(.wide).day())) {
                    HStack(spacing: 8) {
                        Text(d.value > 0 ? "\(NumFmt.grouped(d.value)) \(metric.unit)" : "—").font(.system(.body, design: .rounded, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(d.value > 0 ? .primary : .secondary)
                        if let t = d.target, t > 0, d.value > 0 { Text("\(Int((d.value / t * 100).rounded()))%").font(.footnote).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing) }
                    }
                }
            }
        }
    }
}

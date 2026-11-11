import SwiftUI
import SwiftData
import Charts
import NutritionCore
import NutritionModels

/// Calories detail: range picker, daily intake against your target, and every day's total. Opened from the Calories card.
struct CaloriesDetailScreen: View {
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @State private var range = WeightRange.month

    private let ranges = WeightRange.allCases          // the same six segments as every other detail page
    private var cal: Calendar { .current }

    struct Bucket: Identifiable { let id: Date; let kcal: Double }

    /// Daily totals for days with food logged; weekly averages for the long ranges so the chart stays readable.
    private var daily: [Date: Double] {
        Dictionary(grouping: entries, by: \.day).mapValues { $0.reduce(0) { $0 + $1.nutrition.kcal } }.filter { $0.value > 0 }
    }
    private var weekly: Bool { range == .sixMonths || range == .year || range == .all }
    private var buckets: [Bucket] {
        let end = cal.startOfDay(for: .now)
        let start = range.days.map { cal.date(byAdding: .day, value: -($0 - 1), to: end)! } ?? (daily.keys.min() ?? end)
        let days = daily.filter { $0.key >= start && $0.key <= end }
        guard weekly else { return days.map { Bucket(id: $0.key, kcal: $0.value) }.sorted { $0.id < $1.id } }
        let weeks = Dictionary(grouping: days) { cal.dateInterval(of: .weekOfYear, for: $0.key)?.start ?? $0.key }
        return weeks.map { Bucket(id: $0.key, kcal: $0.value.reduce(0) { $0 + $1.value } / Double($0.value.count)) }.sorted { $0.id < $1.id }
    }
    private var average: Double? { let b = buckets; return b.isEmpty ? nil : b.reduce(0) { $0 + $1.kcal } / Double(b.count) }
    private var target: Double? { targets.baseTarget(on: .now)?.kcal }

    var body: some View {
        List {
            Section {
                Picker("Range", selection: $range) { ForEach(ranges) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if buckets.isEmpty {
                ContentUnavailableView("No food logged", systemImage: "fork.knife", description: Text("Log meals to see your calories over time."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(weekly ? "WEEKLY AVERAGE" : "DAILY AVERAGE").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(NumFmt.grouped(average ?? 0)).font(.largeTitle.weight(.bold)).foregroundStyle(.green)
                            Text("kcal").font(.headline).foregroundStyle(.secondary)
                        }
                    }
                    chart
                }
                Section {
                    NavigationLink { NutritionDayScreen(day: cal.startOfDay(for: .now)) } label: { Label("Nutrients Today", systemImage: "chart.bar.doc.horizontal") }
                    NavigationLink { CalorieRecordsView() } label: { LabeledContent("Show All Data", value: "\(daily.count)") }
                }
            }
        }
        .navigationTitle("Calories").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var chart: some View {
        Chart {
            ForEach(buckets) { b in
                BarMark(x: .value("Date", b.id, unit: weekly ? .weekOfYear : .day), y: .value("kcal", b.kcal)).foregroundStyle(.green.gradient)
            }
            if let target { RuleMark(y: .value("Target", target)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .trailing) { Text("Target").font(.caption2).foregroundStyle(.secondary) } }
        }
        .chartYAxis { AxisMarks(position: .trailing) }
        .frame(height: 220)
        .accessibilityLabel("Calories per day")
    }
}

struct CalorieRecordsView: View {
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    var body: some View {
        let days = Dictionary(grouping: entries, by: \.day).map { ($0.key, $0.value.reduce(0) { $0 + $1.nutrition.kcal }) }.filter { $0.1 > 0 }.sorted { $0.0 > $1.0 }
        List {
            ForEach(days, id: \.0) { d, kcal in
                LabeledContent(d.formatted(.dateTime.weekday(.abbreviated).month().day().year())) { Text("\(NumFmt.grouped(kcal)) kcal").monospacedDigit() }
            }
        }
        .navigationTitle("All Calorie Data").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .overlay { if days.isEmpty { ContentUnavailableView("No data", systemImage: "fork.knife") } }
    }
}

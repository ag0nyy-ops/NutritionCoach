import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Pushed from the Summary card: the weight detail page (not the Progress tab). Same chart, changes and data list as everywhere.
struct WeightDetailScreen: View {
    @Query(sort: \WeightEntry.date, order: .reverse) private var entries: [WeightEntry]
    @Query(filter: #Predicate<Goal> { $0.isActive }, sort: \Goal.startDate, order: .reverse) private var goals: [Goal]
    private var prefs = TrendPrefs()
    @State private var showAdd = false
    @State private var range = WeightRange.month

    var body: some View {
        List {
            if entries.isEmpty {
                ContentUnavailableView("No weigh-ins yet", systemImage: "scalemass", description: Text("Log a weight, or connect Apple Health in Settings."))
                    .listRowBackground(Color.clear)
            } else {
                let spec = MetricSpec(kind: .weight)
                let series = MetricSeries(entries: entries, config: prefs.config)
                let goal = goals.first.map { (kind: $0.kind, kg: $0.goalKg) }
                Section { InsightsCard(series: series, weighInDays: entries.map(\.date), unit: prefs.unit, goal: goal) }
                Section { MetricChartCard(spec: spec, series: series, unit: prefs.unit, goal: goal, range: $range) }
                Section("Change") { MetricChangesCard(spec: spec, points: series.all, unit: prefs.unit, goal: goal?.kind, range: range) }
                Section { NavigationLink { WeightRecordsView() } label: { LabeledContent("Show All Data", value: "\(entries.count)") } }
            }
        }
        .navigationTitle("Trend Weight").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        #if DEBUG
        .onAppear { if let r = DebugLaunch.range { range = r } }
        #endif
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Log weight", systemImage: "plus") { showAdd = true }.tint(.primary) } }
        .sheet(isPresented: $showAdd) { AddWeightSheet().presentationDetents([.medium]).presentationDragIndicator(.visible) }
    }
}

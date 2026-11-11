import SwiftUI
import SwiftData
import Charts
import NutritionCore
import NutritionModels

/// 14 days of steps, active energy, or eaten-vs-burned, from Apple Health and your food log.
struct ActivityDetailScreen: View {
    enum Kind { case steps, energy }
    let kind: Kind
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    @State private var days: [(day: Date, activity: DayActivity)] = []
    @State private var loaded = false

    private func eaten(_ d: Date) -> Double { entries.filter { $0.day == d }.totals.kcal }

    var body: some View {
        List {
            if loaded, days.allSatisfy({ $0.activity.isEmpty }) {
                ContentUnavailableView("No Health data", systemImage: "heart.slash", description: Text("Connect Apple Health in Settings to see steps and energy burned."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        if kind == .steps { stepsChart } else { energyChart }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    ForEach(days.reversed(), id: \.day) { d in
                        HStack {
                            Text(d.day.formatted(.dateTime.weekday(.abbreviated).month().day()))
                            Spacer()
                            Text(kind == .steps ? "\(NumFmt.grouped(d.activity.steps)) steps · \(NumFmt.grouped(d.activity.activeKcal)) active"
                                 : "\(NumFmt.grouped(eaten(d.day))) eaten · \(NumFmt.grouped(d.activity.burned)) burned")
                                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                } header: { Text("Last 14 days") } footer: { if kind == .energy { Text("Burned is Apple Health's estimate (active plus resting), shown for comparison. Your adaptive expenditure comes from your intake and weight trend.") } }
            }
        }
        .navigationTitle(kind == .steps ? "Steps & Active Energy" : "Energy Balance").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { days = await HealthWeightStore().activity(days: 14); loaded = true }
    }

    private var stepsChart: some View {
        Chart(days, id: \.day) { d in
            BarMark(x: .value("Day", d.day, unit: .day), y: .value("Steps", d.activity.steps)).foregroundStyle(.orange).cornerRadius(4)
        }
        .frame(height: 200)
    }

    private var energyChart: some View {
        Chart {
            ForEach(days, id: \.day) { d in
                BarMark(x: .value("Day", d.day, unit: .day), y: .value("kcal", eaten(d.day)), width: .ratio(0.4)).position(by: .value("Series", "Eaten")).foregroundStyle(.green)
                BarMark(x: .value("Day", d.day, unit: .day), y: .value("kcal", d.activity.burned), width: .ratio(0.4)).position(by: .value("Series", "Burned")).foregroundStyle(.orange)
            }
        }
        .chartForegroundStyleScale(["Eaten": Color.green, "Burned": Color.orange])
        .frame(height: 200)
    }
}

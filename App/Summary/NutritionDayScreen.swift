import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// The day's nutrition: totals against targets, per-meal breakdown, and the secondary nutrients. Pushed from Summary.
struct NutritionDayScreen: View {
    let day: Date
    @Query private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]

    init(day: Date) {
        self.day = day
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == day }, sort: \LogEntry.timestamp)
    }

    var body: some View {
        let eaten = entries.totals, target = targets.current(on: day)
        List {
            Section {
                RingsCard(eaten: eaten, target: target).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            Section("Meals") {
                ForEach(Meal.allCases, id: \.self) { m in
                    let rows = entries.filter { $0.meal == m }, n = rows.totals
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.name)
                            Text(rows.isEmpty ? "Not logged" : "\(rows.count) \(rows.count == 1 ? "item" : "items") · \(NumFmt.macros(n))").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(rows.isEmpty ? "—" : "\(NumFmt.grouped(n.kcal)) kcal").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            Section {
                NavigationLink { NutrientDetailScreen(group: nil, day: day) } label: {
                    Label("Nutrients vs Targets", systemImage: "chart.bar.fill")
                }
            } footer: { Text("Electrolytes, minerals and vitamins against your daily targets.") }
            Section {
                let sum = NutrientMath.sum(entries.map(\.panel))
                NutrientPanelView(macros: eaten, amounts: sum.values, partial: sum.partial)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } header: { Text("Nutrition") }
        }
        .navigationTitle(day.formatted(.dateTime.weekday(.wide).month().day())).navigationBarTitleDisplayMode(.inline)
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// One day's log by meal, with the totals against the day's target.
struct TodayView: View {
    @Environment(MacLogState.self) private var state

    var body: some View {
        DayLogView(day: state.day)
            .id(state.day)
            .navigationTitle(title)
            .toolbar {
                ToolbarItemGroup {
                    Button { shift(-1) } label: { Label("Previous Day", systemImage: "chevron.left") }
                    Button("Today") { state.show(.now) }.disabled(Calendar.current.isDateInToday(state.day))
                    Button { shift(1) } label: { Label("Next Day", systemImage: "chevron.right") }
                }
            }
    }

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(state.day) { return "Today" }
        if cal.isDateInYesterday(state.day) { return "Yesterday" }
        return state.day.formatted(.dateTime.weekday(.wide).month().day())
    }

    private func shift(_ days: Int) {
        state.show(Calendar.current.date(byAdding: .day, value: days, to: state.day) ?? state.day)
    }
}

private struct DayLogView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    let day: Date

    init(day: Date) {
        self.day = day
        let start = day
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == start }, sort: \LogEntry.timestamp)
    }

    private var total: Nutrition {
        entries.reduce(Nutrition()) { a, e in
            let n = e.nutrition
            return Nutrition(kcal: a.kcal + n.kcal, protein: a.protein + n.protein, carbs: a.carbs + n.carbs, fat: a.fat + n.fat)
        }
    }

    private var target: DailyTarget? {
        let end = day.addingTimeInterval(86_399)
        return targets.last { $0.effectiveFrom <= end }
    }

    var body: some View {
        List {
            Section {
                TotalsRow(total: total, target: target)
            }
            ForEach(Meal.allCases, id: \.self) { meal in
                let rows = entries.filter { $0.meal == meal }
                Section {
                    if rows.isEmpty {
                        Text("Nothing logged").foregroundStyle(.tertiary)
                    }
                    ForEach(rows) { e in
                        EntryRow(entry: e)
                            .contextMenu {
                                Menu("Move to") {
                                    ForEach(Meal.allCases.filter { $0 != meal }, id: \.self) { m in
                                        Button(MealNames.name(m)) { e.meal = m; try? context.save() }
                                    }
                                }
                                Button("Delete", role: .destructive) { delete(e) }
                            }
                    }
                    .onDelete { idx in idx.map { rows[$0] }.forEach(delete) }
                } header: {
                    HStack {
                        Text(MealNames.name(meal))
                        Spacer()
                        let kcal = rows.reduce(0) { $0 + $1.nutrition.kcal }
                        if kcal > 0 { Text("\(Fmt.int(kcal)) kcal").monospacedDigit() }
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func delete(_ e: LogEntry) {
        context.delete(e)          // the iPhone removes the Health copy when this sync reaches it
        try? context.save()
    }
}

private struct TotalsRow: View {
    let total: Nutrition
    let target: DailyTarget?

    var body: some View {
        HStack(spacing: 28) {
            stat("Calories", total.kcal, target?.kcal, unit: "kcal")
            stat("Protein", total.protein, target?.protein, unit: "g")
            stat("Carbs", total.carbs, target?.carbs, unit: "g")
            stat("Fat", total.fat, target?.fat, unit: "g")
            Spacer()
        }
        .padding(.vertical, 6)
    }

    private func stat(_ name: String, _ value: Double, _ goal: Double?, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Fmt.int(value)).font(.title2.weight(.semibold)).monospacedDigit()
                if let goal, goal > 0 { Text("/ \(Fmt.int(goal)) \(unit)").font(.caption).foregroundStyle(.secondary) }
                else { Text(unit).font(.caption).foregroundStyle(.secondary) }
            }
            if let goal, goal > 0 {
                ProgressView(value: min(value / goal, 1)).frame(width: 110)
            }
        }
    }
}

private struct EntryRow: View {
    let entry: LogEntry
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayName)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Fmt.int(entry.nutrition.kcal)) kcal").monospacedDigit().foregroundStyle(.secondary)
        }
    }
    private var detail: String {
        var parts: [String] = []
        if entry.food != nil {
            if let s = entry.servings { parts.append("\(Fmt.one(s)) × \(entry.food?.servingLabel ?? "serving")") }
            else { parts.append("\(Fmt.int(entry.grams)) g") }
        } else if entry.isImported, !entry.sourceName.isEmpty {
            parts.append(entry.sourceName)
        }
        parts.append(Fmt.macros(entry.nutrition))
        return parts.joined(separator: " · ")
    }
}

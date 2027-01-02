import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

struct FoodLogView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var detail: FoodDetailTarget?
    @State private var copy: CopyRequest?
    @State private var quickEdit: LogEntry?

    var body: some View {
        @Bindable var router = router
        NavigationStack {
            DayLog(day: router.logDay, openEntry: { e in if e.food == nil { quickEdit = e } else { detail = FoodDetailTarget(entry: e) } },
                   copyMeal: { meal, entries in copy = CopyRequest(kind: .meal(meal, entries)) })
                .id(router.logDay)
                .navigationTitle("Food")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 2) {
                            Button("Previous Day", systemImage: "chevron.left") { shiftDay(-1) }.labelStyle(.iconOnly)
                            DatePicker("Date", selection: Binding(get: { router.logDay }, set: { router.logDay = Calendar.current.startOfDay(for: $0) }), displayedComponents: .date)
                                .labelsHidden().sensoryFeedback(.selection, trigger: router.logDay)
                            Button("Next Day", systemImage: "chevron.right") { shiftDay(1) }.labelStyle(.iconOnly)
                        }
                        .tint(.primary)
                    }
                    ToolbarItem(placement: .topBarTrailing) { copyMenu.tint(.primary) }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Log", systemImage: "plus") { router.presentAdd() }
                            .primaryToolbarAction()
                    }
                }
                .sheet(item: $detail) { FoodDetailView(target: $0).tallSheet() }
                .sheet(item: $copy) { CopySheet(request: $0, destination: router.logDay).tallSheet() }
                .sheet(item: $quickEdit) { QuickAddSheet(meal: $0.meal, day: $0.day, editing: $0).shortSheet() }
        }
    }

    private var copyMenu: some View {
        Menu {
            Button("Copy Yesterday", systemImage: "arrow.uturn.backward") { copyDay(-1) }
            Button("Copy Same Day Last Week", systemImage: "calendar") { copyDay(-7) }
            Button("Copy From a Day…", systemImage: "calendar.badge.clock") { copy = CopyRequest(kind: .day) }
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .accessibilityLabel("Copy a previous day")
    }

    private func shiftDay(_ n: Int) {
        if let d = Calendar.current.date(byAdding: .day, value: n, to: router.logDay) { router.logDay = Calendar.current.startOfDay(for: d) }
    }

    private func copyDay(_ offset: Int) {
        let cal = Calendar.current
        guard let source = cal.date(byAdding: .day, value: offset, to: router.logDay) else { return }
        let d = cal.startOfDay(for: source)
        let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == d }))) ?? []
        FoodRepository.copy(entries, to: router.logDay, context: context)
    }
}

/// The day's content. Built per day so the query can filter on it.
private struct DayLog: View {
    let day: Date
    let openEntry: (LogEntry) -> Void
    let copyMeal: (Meal, [LogEntry]) -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var entries: [LogEntry]
    @Query private var status: [DayStatus]
    @State private var generating: GenerateRequest?
    @State private var partialBelow = 0.0          // calories under which this day looks half-logged; 0 = not a past day logged here
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    private var importModel = HealthImportModel.shared

    init(day: Date, openEntry: @escaping (LogEntry) -> Void, copyMeal: @escaping (Meal, [LogEntry]) -> Void) {
        self.day = day; self.openEntry = openEntry; self.copyMeal = copyMeal
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == day }, sort: \LogEntry.timestamp)
        _status = Query(filter: #Predicate<DayStatus> { $0.day == day })
    }

    var body: some View {
        List {
            Section { AggressiveBannerHost() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            PhotoInboxSection()
            if importModel.isRunning {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Importing your Apple Health nutrition history…", systemImage: "heart.text.square").font(.subheadline.weight(.semibold)).symbolEffect(.pulse, isActive: importModel.isRunning)
                        ProgressView(value: importModel.progress).tint(.pink)
                        Text("\(importModel.imported) entries so far. You can keep using the app.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            Section { statsRow }
            partialDaySection
            ForEach(Meal.allCases, id: \.self) { meal in mealSection(meal) }
        }
        .task(id: entries.totals.kcal) { partialBelow = threshold() }
        .sheet(item: $generating) { GenerateMealSheet(meal: $0.meal, day: day).tallSheet() }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .contentMargins(.bottom, 80, for: .scrollContent)
    }

    // MARK: summary

    /// What's left in a row of its own: four columns when every number fits at full size, else 2 x 2, else one per line
    /// (bigger text, Bold Text and Display Zoom all push it down a step instead of shrinking the numbers).
    private var statsRow: some View {
        let eaten = entries.totals
        let target = targets.current(on: day)
        let stats = [
            stat(.calories, left: target.map { $0.kcal - eaten.kcal }, eaten: eaten.kcal, target: target?.kcal, unit: "", label: "kcal"),
            stat(.protein, left: target.map { $0.protein - eaten.protein }, eaten: eaten.protein, target: target?.protein, unit: "g", label: "protein"),
            stat(.carbs, left: target.map { $0.carbs - eaten.carbs }, eaten: eaten.carbs, target: target?.carbs, unit: "g", label: "carbs"),
            stat(.fat, left: target.map { $0.fat - eaten.fat }, eaten: eaten.fat, target: target?.fat, unit: "g", label: "fat"),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { ForEach(0..<4, id: \.self) { stats[$0] } }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow { stats[0]; stats[1] }
                    GridRow { stats[2]; stats[3] }
                }
                VStack(alignment: .leading, spacing: 12) { ForEach(0..<4, id: \.self) { stats[$0] } }
            }
            if target == nil {
                Text("Set up your plan to see what's left.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// With a target: what's left (or "over") and a bar of how far along the day is, like the Health app's progress cards. Without: what you've eaten.
    private func stat(_ m: Macro, left: Double?, eaten: Double, target: Double?, unit: String, label: String) -> some View {
        let v = left ?? eaten
        let over = (left ?? 0) < 0
        return VStack(alignment: .leading, spacing: 3) {
            // one Text so VoiceOver reads "40g" as one value; the unit is drawn smaller, like Health
            Text(unit.isEmpty ? "\(Text(NumFmt.grouped(abs(v))))" : "\(Text(NumFmt.int(abs(v))))\(Text(unit).font(Theme.Typography.unit))")
                .font(Theme.Typography.metric).monospacedDigit()
                .foregroundStyle(over ? Color.caloriesOver : m.color).lineLimit(1).minimumScaleFactor(0.8).rolling(v)
            Text(left == nil ? label : "\(label) \(over ? "over" : "left")")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            if let target, target > 0 {
                ProgressView(value: min(1, max(0, eaten / target)))
                    .tint(over ? Color.caloriesOver : m.color)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)          // no width of its own, so only the text decides how many columns fit
                    .accessibilityHidden(true)          // the number above already says how much is left
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    // MARK: half-logged days

    /// A past day far under your usual one is left out of the burn estimate until you say it was everything.
    @ViewBuilder private var partialDaySection: some View {
        if !entries.isEmpty, entries.totals.kcal < partialBelow {
            let counted = status.contains(where: \.isComplete)
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(counted ? "Counted in your burn estimate." : "This day looks partly logged, so it isn't counted in your burn estimate.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(counted ? "Don't count it" : "I logged everything") { setCounted(!counted) }
                        .font(.subheadline.weight(.semibold)).buttonStyle(.borderless)
                }
            }
        }
    }

    private func setCounted(_ counted: Bool) {
        status.forEach { context.delete($0) }
        if counted { context.insert(DayStatus(day: day, isComplete: true)) }
        try? context.save()
    }

    private func threshold() -> Double {
        let cal = Calendar.current, today = cal.startOfDay(for: .now)
        guard day < today, let from = cal.date(byAdding: .day, value: -28, to: day), let to = cal.date(byAdding: .day, value: 28, to: day) else { return 0 }
        let near = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day >= from && $0.day <= to && $0.day < today }))) ?? []
        var kcal: [Date: Double] = [:]
        for e in near { kcal[cal.startOfDay(for: e.day), default: 0] += e.nutrition.kcal }
        // a day imported from Health follows its own rules (no button for it)
        let imported = entries.filter(\.isImported).reduce(0) { $0 + $1.nutrition.kcal }
        guard imported < Completeness.importedDayShare * max(entries.totals.kcal, 1) else { return 0 }
        return Completeness.partialThreshold(around: day, kcalByDay: kcal)
    }

    // MARK: meals

    private func mealSection(_ meal: Meal) -> some View {
        let rows = entries.filter { $0.meal == meal }
        let total = rows.totals.kcal
        return Section {
            ForEach(rows) { e in
                Button { openEntry(e) } label: {
                    // at accessibility sizes the calories go under the name: beside it they left the name a column too narrow to read
                    let names = VStack(alignment: .leading, spacing: 1) {
                        Text(e.displayName).font(.body).oneLineUnlessLargeText()
                        Text(e.detailText).font(.footnote).foregroundStyle(.secondary).oneLineUnlessLargeText()
                    }
                    Group {
                        if typeSize.isAccessibilitySize {
                            VStack(alignment: .leading, spacing: 4) { names; Text("\(NumFmt.int(e.nutrition.kcal)) kcal").monospacedDigit().foregroundStyle(.secondary) }
                        } else {
                            HStack(spacing: 10) { names; Spacer(minLength: 8); Text(NumFmt.int(e.nutrition.kcal)).font(.system(.body, design: .rounded)).monospacedDigit().foregroundStyle(.secondary) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(e) }
                    Button("Edit", systemImage: "pencil") { openEntry(e) }.tint(.blue)
                }
                .swipeActions(edge: .leading) {
                    Button("Log Again", systemImage: "plus.circle") { FoodRepository.copy([e], to: day, meal: meal, context: context) }.tint(.actionGreen)
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { openEntry(e) }
                    Button("Log Again", systemImage: "plus.circle") { FoodRepository.copy([e], to: day, meal: meal, context: context) }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(e) }
                }
            }
            if rows.isEmpty {
                Button {
                    router.presentAdd(meal: meal)
                } label: {
                    Label("Add Food", systemImage: "plus.circle.fill").foregroundStyle(Color.actionGreen)
                }
            }
            Button { generating = GenerateRequest(meal: meal) } label: {
                Label("Generate meal", systemImage: "sparkles").foregroundStyle(Color.actionGreen)
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(meal.name).font(.headline).foregroundStyle(.primary)
                Spacer()
                Text(rows.isEmpty ? "" : "\(NumFmt.int(total)) kcal").font(.system(.subheadline, design: .rounded, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            }
            .textCase(nil)
            .contextMenu {
                Button("Add Food", systemImage: "plus") { router.presentAdd(meal: meal) }
                if !rows.isEmpty { Button("Copy \(meal.name) to Another Day…", systemImage: "doc.on.doc") { copyMeal(meal, rows) } }
            }
        }
    }

    private func delete(_ e: LogEntry) {
        FoodRepository.removeFromHealth(e)
        context.delete(e)
        try? context.save()
    }
}

struct GenerateRequest: Identifiable { let id = UUID(); let meal: Meal }

// MARK: copying a day or a meal

struct CopyRequest: Identifiable {
    enum Kind { case day; case meal(Meal, [LogEntry]) }
    let id = UUID()
    let kind: Kind
}

/// Pick a day: copy that day's food here (`.day`), or copy this meal to the picked day (`.meal`).
struct CopySheet: View {
    let request: CopyRequest
    let destination: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var picked = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(title, selection: $picked, displayedComponents: .date).datePickerStyle(.graphical)
            }
            .navigationTitle(navTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Copy", systemImage: "checkmark") { run() } }
            }
        }
    }

    private var title: String { if case .meal = request.kind { "Copy to" } else { "Copy from" } }
    private var navTitle: String { if case .meal(let m, _) = request.kind { "Copy \(m.name)" } else { "Copy a Day" } }

    private func run() {
        let cal = Calendar.current
        switch request.kind {
        case .day:
            let d = cal.startOfDay(for: picked)
            let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == d }))) ?? []
            FoodRepository.copy(entries, to: destination, context: context)
        case .meal(_, let entries):
            FoodRepository.copy(entries, to: picked, context: context)
        }
        dismiss()
    }
}

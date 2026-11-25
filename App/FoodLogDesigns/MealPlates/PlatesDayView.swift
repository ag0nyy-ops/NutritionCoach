import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// One day of plates: a slim "table" strip with the day's totals, then a plate per meal.
struct PlatesDayView: View {
    let day: Date
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query private var entries: [LogEntry]
    @Query private var recent: [LogEntry]
    @Query private var statuses: [DayStatus]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @State private var board = PlatesBoard()
    private let logDay: () -> Date
    private let touch: () -> Void

    init(day: Date, logDay: @escaping () -> Date, touch: @escaping () -> Void) {
        let start = Calendar.current.startOfDay(for: day)
        let cutoff = Calendar.current.date(byAdding: .day, value: -21, to: start) ?? start
        self.day = start
        self.logDay = logDay
        self.touch = touch
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == start }, sort: \LogEntry.timestamp)
        _recent = Query(filter: #Predicate<LogEntry> { $0.day >= cutoff && $0.day < start }, sort: \LogEntry.timestamp, order: .reverse)
        _statuses = Query(filter: #Predicate<DayStatus> { $0.day == start })
    }

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    private var nowMeal: Meal? { isToday ? FoodRepository.defaultMeal() : nil }
    private var isComplete: Bool { statuses.first?.isComplete ?? false }
    private var target: DailyTarget? { targets.current(on: day) }

    private func onPlate(_ m: Meal) -> [LogEntry] { entries.filter { $0.meal == m } }

    /// The foods you've had most at this meal over the last three weeks (not already on the plate today), most used first.
    private func usual(_ m: Meal) -> [FoodItem] {
        let today = Set(onPlate(m).compactMap { $0.food?.id })
        var counts: [UUID: (food: FoodItem, n: Int)] = [:]
        for e in recent where e.meal == m {
            guard let f = e.food, !today.contains(f.id) else { continue }
            counts[f.id, default: (f, 0)].n += 1
        }
        return counts.values.sorted { $0.n == $1.n ? $0.food.name < $1.food.name : $0.n > $1.n }.prefix(6).map(\.food)
    }

    private func yesterday(_ m: Meal) -> [LogEntry] {
        guard let y = Calendar.current.date(byAdding: .day, value: -1, to: day) else { return [] }
        return recent.filter { $0.meal == m && Calendar.current.isDate($0.day, inSameDayAs: y) && !$0.isImported }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.cardGap) {
                PlatesTableStrip(entries: entries, target: target)
                ForEach(Meal.allCases, id: \.self) { m in
                    PlateCard(meal: m, entries: onPlate(m), allEntries: entries, isNow: m == nowMeal,
                              usual: usual(m), yesterday: yesterday(m))
                }
                dayDone
            }
            .padding(.horizontal, Theme.Spacing.screenMargin)
            .padding(.top, Theme.Spacing.xs)
            .padding(.bottom, Theme.Spacing.xxl)
            .animation(Theme.Motion.snappy, value: entries.map(\.id))
            .animation(Theme.Motion.snappy, value: board.openTray)
            .animation(Theme.Motion.snappy, value: board.selected)
        }
        .scrollDismissesKeyboard(.interactively)
        .environment(board)
        .onAppear {
            board.context = context
            board.logDay = logDay
            board.touch = touch
            if isToday, entries.isEmpty, board.openTray == nil { board.openTray = nowMeal }     // an empty today opens on the meal you're likely logging
        }
        .task(id: board.flash?.id) {
            guard let id = board.flash?.id else { return }
            try? await Task.sleep(for: .seconds(4))
            if board.flash?.id == id { withAnimation(Theme.Motion.snappy) { board.flash = nil } }
        }
        .sensoryFeedback(.success, trigger: board.flash?.id) { _, new in new != nil }
        .fullScreenCover(item: $board.scan) { s in
            ScannerView(mode: s.mode, meal: s.meal, day: s.day).environment(router)
        }
    }

    private var dayDone: some View {
        Button {
            board.setComplete(!isComplete, day: day)
        } label: {
            Label(isComplete ? "Day complete" : "Mark day complete", systemImage: isComplete ? "checkmark.seal.fill" : "checkmark.seal")
        }
        .buttonStyle(.healthSecondary)
        .accessibilityHint("Complete days count toward your expenditure estimate.")
        .padding(.top, Theme.Spacing.xxs)
    }
}

/// The day at a glance, drawn as the table the plates sit on: one bar split by plate (how much each meal brought), against the target.
struct PlatesTableStrip: View {
    let entries: [LogEntry]
    let target: DailyTarget?

    private var total: Nutrition { entries.totals }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Calories", systemImage: Theme.Symbol.calories)
                .font(Theme.Typography.category).foregroundStyle(over ? Theme.Palette.caloriesOver : Theme.Palette.calories)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                Text(NumFmt.grouped(total.kcal))
                    .metricValue(Theme.Typography.metricLarge)
                    .foregroundStyle(over ? Theme.Palette.caloriesOver : Color.primary)
                    .animation(Theme.Motion.snappy, value: total.kcal)
                Text(target.map { "of \(NumFmt.grouped($0.kcal)) kcal" } ?? "kcal")
                    .font(Theme.Typography.unit).foregroundStyle(.secondary)
            }
            mealBar
            FlowLayout(spacing: Theme.Spacing.xs, lineSpacing: Theme.Spacing.xs) {
                macro("P", total.protein, target?.protein, Theme.Palette.protein)
                macro("C", total.carbs, target?.carbs, Theme.Palette.carbs)
                macro("F", total.fat, target?.fat, Theme.Palette.fat)
            }
        }
        .healthCard()
        .accessibilityElement(children: .combine)
    }

    private var over: Bool { target.map { total.kcal > $0.kcal } ?? false }

    private func macro(_ letter: String, _ value: Double, _ goal: Double?, _ color: Color) -> some View {
        MetricPill(value: "\(NumFmt.int(value))\(goal.map { "/\(NumFmt.int($0))" } ?? "")", unit: "g", label: letter, tint: color)
    }

    /// Each meal's calories as a stretch of one bar, shaded by plate; the track is the day's target.
    private var mealBar: some View {
        GeometryReader { geo in
            let scale = max(target?.kcal ?? 0, total.kcal, 1)
            HStack(spacing: Theme.Spacing.hairline) {
                ForEach(Meal.allCases, id: \.self) { m in
                    let kcal = entries.filter { $0.meal == m }.reduce(0) { $0 + $1.nutrition.kcal }
                    if kcal > 0 {
                        Capsule()
                            .fill((over ? Theme.Palette.caloriesOver : Theme.Palette.calories).opacity(PlatesStyle.shade(m)))
                            .frame(width: max(4, geo.size.width * kcal / scale))
                    }
                }
                Spacer(minLength: 0)
            }
            .background(Theme.Surface.fill, in: Capsule())
        }
        .frame(height: Theme.Spacing.xs)
        .accessibilityHidden(true)
    }
}

enum PlatesStyle {
    /// Breakfast lightest, snacks deepest, so the table bar reads plate by plate.
    static func shade(_ m: Meal) -> Double {
        switch m { case .breakfast: 0.45; case .lunch: 0.65; case .dinner: 0.85; case .snacks: 1.0 }
    }
    static let plateRadius: CGFloat = Theme.Radius.card
}

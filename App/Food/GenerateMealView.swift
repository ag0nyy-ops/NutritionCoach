import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// What is left of the day for one meal: the calorie room, the protein room and how far each nutrient ceiling is.
enum DayBudget {
    static func make(meal: Meal, day: Date, entries: [LogEntry], targets: [DailyTarget]) -> (budget: MealBudget?, panel: NutrientAmounts, partial: Set<String>) {
        let cal = Calendar.current
        let today = entries.filter { cal.isDate($0.timestamp, inSameDayAs: day) }
        let sum = NutrientMath.sum(today.map(\.panel))
        guard let t = targets.baseTarget(on: day), t.kcal > 0 else { return (nil, sum.values, sum.partial) }
        let eaten = today.map(\.nutrition)
        let idx = Meal.allCases.firstIndex(of: meal) ?? 0
        let held = (idx + 1 ..< Meal.allCases.count).reduce(0.0) { $0 + MealBudget.defaultShare($1) } * t.kcal
        let breakfastLogged = today.contains { $0.meal == .breakfast }
        var b = MealBudget(targetKcal: t.kcal, eatenKcal: eaten.reduce(0) { $0 + $1.kcal }, heldBackKcal: held,
                           proteinTarget: t.protein > 0 ? t.protein : nil, eatenProtein: eaten.reduce(0) { $0 + $1.protein })
        b.headroom = LimitWatch.headroom(amounts: sum.values, targets: NutrientTargetStore.targets(), age: EnergyProfile.load()?.age(on: .now))
        return (b.sized(for: meal.rawValue, breakfastLogged: breakfastLogged), sum.values, sum.partial)
    }
}

/// "Generate meal" under Add Food: four ways to get a meal that fits what's left of today.
struct GenerateMealSheet: View {
    let meal: Meal
    let day: Date
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(MealMode.allCases) { mode in
                        NavigationLink {
                            GeneratedMealView(mode: mode, meal: meal, day: day, onDone: { dismiss() })
                        } label: {
                            Label { VStack(alignment: .leading, spacing: 2) { Text(mode.title).font(.headline); Text(mode.subtitle).font(.footnote).foregroundStyle(.secondary) } }
                                icon: { Image(systemName: mode.symbol).frame(width: 28).foregroundStyle(Color.actionGreen) }
                        }
                    }
                } footer: {
                    Text("Each one fits what's left of today for \(meal.name.lowercased()), holds room back for later meals and keeps your nutrient limits in mind. It uses your own foods where you have them. Try another gives a different meal.")
                }
            }
            .navigationTitle("Generate \(meal.name)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

private enum Outcome { case meal(GeneratedMeal), builder(ChainBuilderMenu), none(String) }

struct GeneratedMealView: View {
    let mode: MealMode
    let meal: Meal
    let day: Date
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @Query private var library: [FoodItem]
    @State private var seed: UInt64 = 0
    @State private var outcome: Outcome?
    @State private var chainFile: String?          // nil = any chain
    @State private var working = false
    @State private var saved = false

    private var day0: (budget: MealBudget?, panel: NutrientAmounts, partial: Set<String>) { DayBudget.make(meal: meal, day: day, entries: entries, targets: targets) }

    var body: some View {
        Group {
            switch outcome {
            case nil: ProgressView("Putting a meal together…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .none(let why)?: ContentUnavailableView("Nothing fits", systemImage: "fork.knife", description: Text(why))
            case .builder(let menu)?: builderCard(menu)
            case .meal(let g)?: mealList(g)
            }
        }
        .navigationTitle(mode.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if mode == .fastFood {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Chain", selection: $chainFile) {
                            Text("Any chain").tag(String?.none)
                            ForEach(ChainMenuStore.chains, id: \.file) { Text($0.name).tag(String?.some($0.file)) }
                        }
                    } label: { Label(chainFile.flatMap { f in ChainMenuStore.chains.first { $0.file == f }?.name } ?? "Any chain", systemImage: "line.3.horizontal.decrease.circle") }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { bar }
        .task(id: "\(seed)-\(chainFile ?? "")") { await generate() }
        .sensoryFeedback(.success, trigger: saved)
    }

    // MARK: result

    private func mealList(_ g: GeneratedMeal) -> some View {
        let n = g.total
        return List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(g.title).font(.title3.weight(.semibold))
                    if let m = g.minutes { Label("About \(m) min", systemImage: "clock").font(.footnote).foregroundStyle(.secondary) }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Int(n.kcal.rounded()))").font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        Text("kcal").foregroundStyle(.secondary)
                    }
                    Text("P \(Int(n.protein.rounded())) · C \(Int(n.carbs.rounded())) · F \(Int(n.fat.rounded())) g").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    if let b = day0.budget { Text("Leaves \(Int(b.leftAfter(n.kcal).rounded())) kcal for later").font(.footnote.weight(.semibold)).foregroundStyle(Theme.Palette.calories) }
                    if let w = limitNote(g) {
                        Label("\(w.limit.nutrient.displayName) \(w.level == .over ? "over" : "close to") today's limit with this: \(Int((w.fraction * 100).rounded()))%", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold)).foregroundStyle(w.level == .over ? Theme.Palette.recoveryLow : Theme.Palette.recoveryStrained)
                    }
                }
            }
            Section(g.mode == .fastFood ? "Order" : "Ingredients") {
                ForEach(g.parts) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text(p.label); Text(p.amountText).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text("\(Int(p.nutrition.kcal.rounded())) kcal").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            if !g.steps.isEmpty {
                Section("Steps") {
                    ForEach(Array(g.steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(i + 1)").font(.headline).foregroundStyle(Color.actionGreen).frame(width: 22); Text(s) }
                    }
                }
            }
        }
    }

    private func builderCard(_ menu: ChainBuilderMenu) -> some View {
        List {
            Section {
                NavigationLink {
                    ChainBuilderView(menu: menu, meal: meal, day: day, autoGenerate: true, onDone: onDone)
                } label: {
                    Label { VStack(alignment: .leading, spacing: 2) { Text("\(menu.chain), built for you").font(.headline); Text("Opens its builder with a build already made to fit").font(.footnote).foregroundStyle(.secondary) } }
                        icon: { Image(systemName: "sparkles").foregroundStyle(Color.actionGreen) }
                }
            } footer: { Text("\(menu.chain) lets you build your own, so the meal is made in its builder where you can change any piece.") }
        }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            Button { seed &+= 1 } label: {
                Label("Try another", systemImage: "sparkles").frame(maxWidth: .infinity).font(.headline).padding(.vertical, 14).foregroundStyle(.white)
                    .background(Color(red: 0.07, green: 0.30, blue: 0.15), in: Theme.Shapes.control)
            }
            .buttonStyle(.plain).disabled(working)
            if case .meal(let g)? = outcome {
                Button { log(g) } label: { Text("Log \(Int(g.total.kcal.rounded())) kcal").frame(maxWidth: .infinity) }.buttonStyle(.healthPrimary)
            }
        }
        .padding(.horizontal).padding(.vertical, 10).background(.bar)
    }

    private func limitNote(_ g: GeneratedMeal) -> LimitStatus? {
        var all = day0.panel
        for (k, v) in g.amounts { all[k, default: 0] += v }
        return LimitWatch.statuses(amounts: all, partial: day0.partial, targets: NutrientTargetStore.targets(), age: EnergyProfile.load()?.age(on: .now)).first { $0.level >= .close }
    }

    // MARK: making and logging

    private func generate() async {
        guard let budget = day0.budget else { outcome = .none("Set a calorie target in Plan to generate meals that fit your day."); return }
        working = true; defer { working = false }
        if mode == .fastFood { outcome = await fastFood(budget); return }
        let templates = (Bundle.main.url(forResource: "meal-recipes", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? RecipeTemplate.load($0) }) ?? []
        let wanted = templates.filter { $0.meal == meal.rawValue }.flatMap(\.ingredients)
        let resolved = await resolveAll(wanted)
        let g = MealComposer.compose(mode: mode, meal: meal.rawValue, templates: templates, budget: budget, seed: seed) { resolved[$0.prefix] }
        outcome = g.map(Outcome.meal) ?? .none("Not enough room left for \(meal.name.lowercased()), or every idea would pass a nutrient limit. Try another mode.")
    }

    private func fastFood(_ budget: MealBudget) async -> Outcome {
        var files = ChainMenuStore.chains.map(\.file)
        if let f = chainFile { files = [f] } else { var r = SplitMixLocal(seed: seed &+ 77); files.shuffle(using: &r) }
        for f in files {
            if ChainMenuStore.builderFiles.contains(f), let m = ChainMenuStore.menu(file: f) { return .builder(m) }
            if let m = ChainMenuStore.menu(file: f), let g = FastFoodComposer.compose(menu: m, meal: meal.rawValue, budget: budget, seed: seed) { return .meal(g) }
        }
        return .none(chainFile == nil ? "No chain has a meal that fits what's left." : "That chain has nothing that fits what's left. Try another chain.")
    }

    /// Each ingredient's food: one of your own that you have logged, else the database entry the recipe names.
    private func resolveAll(_ ings: [RecipeTemplate.Ingredient]) async -> [String: ResolvedFood] {
        let index = await FoodSearchHub.shared.engine.index
        let own = library.filter { $0.useCount > 0 && $0.brand.isEmpty && ($0.source == .usda || $0.source == .custom) }
        var out: [String: ResolvedFood] = [:]
        for ing in ings where out[ing.prefix] == nil {
            let words = ing.label.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).prefix(2)
            if let mine = own.first(where: { f in let n = f.name.lowercased(); return !words.isEmpty && words.allSatisfy { n.contains($0) } }) {
                out[ing.prefix] = ResolvedFood(candidate: FoodRepository.candidate(mine)); continue
            }
            let toks = ing.prefix.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 }.prefix(4)
            guard let index, !toks.isEmpty else { continue }
            let rows = index.candidates(match: toks.map { "\"\($0)\"" }.joined(separator: " AND "), kinds: [.foundation, .srLegacy, .fndds], limit: 60)
            if let row = rows.first(where: { $0.name.lowercased().hasPrefix(ing.prefix.lowercased()) }), let c = index.food(key: row.key) { out[ing.prefix] = ResolvedFood(candidate: c) }
        }
        return out
    }

    /// Logs every ingredient as its own entry, so each shows in the log by name with its grams (or one entry per menu item).
    private func log(_ g: GeneratedMeal) {
        for p in g.parts {
            let food = FoodRepository.upsert(p.candidate, context: context)
            if p.isMenuItem { FoodRepository.log(food: food, grams: 100, servings: 1, unit: .servings, amount: 1, meal: meal, day: day, context: context) }
            else { FoodRepository.log(food: food, grams: p.grams, meal: meal, day: day, context: context) }
        }
        saved.toggle(); onDone()
    }
}

private struct SplitMixLocal: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31)
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// The Search tab: one box that finds foods, recipes, weigh-ins, body composition, settings and past meals,
/// grouped by type like Spotlight. (Adding food is the + button on Food Log and Summary.)
struct GlobalSearchView: View {
    @Environment(AppRouter.self) private var router
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    @Query(sort: \WeightEntry.date, order: .reverse) private var weights: [WeightEntry]
    @Query(sort: \BodyMetricEntry.date, order: .reverse) private var metrics: [BodyMetricEntry]
    @Query(sort: \LogEntry.timestamp, order: .reverse) private var logs: [LogEntry]
    private var prefs = TrendPrefs()
    @State private var query = ""
    @State private var model = FoodSearchModel()
    @State private var detail: FoodDetailTarget?
    @State private var showSettings = false

    private var q: String { query.trimmingCharacters(in: .whitespaces) }
    private var date: Date? { SearchQuery.date(in: q) }

    var body: some View {
        NavigationStack {
            List {
                if q.isEmpty {
                    ContentUnavailableView {
                        Label("Search Everything", systemImage: "magnifyingglass")
                    } description: {
                        Text("Find foods, recipes, past meals, body fat, a day’s weigh‑in (“nov 5”) or a setting (“goal weight”).")
                    }
                    .listRowBackground(Color.clear)
                } else {
                    results
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Foods, weigh-ins, meals, settings")
            .navigationTitle("Search")
            .task(id: query) { model.query = date == nil ? q : ""; await model.fetch(library: localCandidates) }    // a date isn't a food: skip the online lookup
            .sheet(item: $detail) { FoodDetailView(target: $0).tallSheet() }
            .sheet(isPresented: $showSettings) { SettingsView().tallSheet() }
            .contentMargins(.bottom, 80, for: .scrollContent)
            #if DEBUG
            .onAppear { if let g = UserDefaults.standard.string(forKey: "globalQuery") { query = g } }
            #endif
        }
    }

    // MARK: results

    @ViewBuilder private var results: some View {
        let foods = foodResults, recipes = recipeResults, wts = weightResults, comp = compositionResults,
            sets = settingsResults, meals = mealResults
        if foods.isEmpty && recipes.isEmpty && wts.isEmpty && comp.isEmpty && sets.isEmpty && meals.isEmpty {
            if model.loading { HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) } }
            else { ContentUnavailableView.search(text: q).listRowBackground(Color.clear) }
        }
        if model.offline { Section { Label(FoodRowText.friendly(model.errors), systemImage: "wifi.slash").foregroundStyle(.secondary) } }
        if !foods.isEmpty {
            Section("Foods") { ForEach(foods.prefix(8)) { c in foodRow(c) } }
        }
        if !recipes.isEmpty {
            Section("Recipes") { ForEach(recipes) { c in foodRow(c) } }
        }
        if !meals.isEmpty {
            Section("Past Meals") {
                ForEach(meals.prefix(10), id: \.id) { m in
                    Button {
                        router.pickLogDay(m.day); router.tab = .food
                    } label: {
                        HStack {
                            Image(systemName: "fork.knife").foregroundStyle(.green).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(m.meal.name) · \(m.day.formatted(.dateTime.weekday(.abbreviated).month().day()))")
                                Text(m.summary).font(.footnote).foregroundStyle(.secondary).oneLineUnlessLargeText()
                            }
                            Spacer()
                            Text("\(NumFmt.grouped(m.kcal)) kcal").foregroundStyle(.secondary).monospacedDigit().font(.subheadline)
                        }
                    }.foregroundStyle(.primary)
                }
            }
        }
        if !wts.isEmpty {
            Section("Weigh-ins") {
                ForEach(wts.prefix(6)) { e in
                    NavigationLink { WeightDetailScreen() } label: {
                        HStack {
                            Image(systemName: "scalemass.fill").foregroundStyle(.purple).frame(width: 24)
                            Text("\(Fmt.weight(e.kg, prefs.unit)) \(prefs.unit.rawValue)").font(Theme.Typography.metricSmall).monospacedDigit()
                            Spacer()
                            Text(e.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary).font(.subheadline)
                        }
                    }
                }
            }
        }
        if !comp.isEmpty {
            Section("Body Composition") {
                ForEach(comp.prefix(6)) { e in
                    let kind: MetricKind = e.kind == .bodyFat ? .bodyFat : .leanMass
                    let spec = MetricSpec(kind: kind)
                    NavigationLink { MetricDetailScreen(kind: kind) } label: {
                        HStack {
                            Image(systemName: spec.symbol).foregroundStyle(spec.tint).frame(width: 24)
                            Text("\(spec.title) \(spec.format(e.value, prefs.unit)) \(spec.unitLabel(prefs.unit))").monospacedDigit()
                            Spacer()
                            Text(e.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary).font(.subheadline)
                        }
                    }
                }
            }
        }
        if !sets.isEmpty {
            Section("Settings") {
                ForEach(sets, id: \.title) { s in
                    Button { showSettings = true } label: {
                        HStack { Image(systemName: s.symbol).foregroundStyle(.gray).frame(width: 24); Text(s.title); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary) }
                    }.foregroundStyle(.primary)
                }
            }
        }
    }

    private func foodRow(_ c: FoodCandidate) -> some View {
        Button {
            detail = FoodDetailTarget(candidate: c, meal: FoodRepository.defaultMeal(), day: Calendar.current.startOfDay(for: .now), applied: model.applied(c))
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).oneLineUnlessLargeText()
                    Text(FoodRowText.subtitle(c, portion: nil, applied: model.applied(c))).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                Text(FoodRowText.kcal(c, portion: nil, applied: model.applied(c))).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        }.foregroundStyle(.primary)
    }

    // MARK: matching

    private var localCandidates: [FoodCandidate] { library.map(FoodRepository.candidate) }
    private var foodResults: [FoodCandidate] { model.results(local: localCandidates).filter { $0.source != .recipe } }
    private var recipeResults: [FoodCandidate] { localCandidates.filter { $0.source == .recipe && FoodSearch.textScore($0, query: q) > 0 } }

    private var weightResults: [WeightEntry] {
        if let d = date { return weights.filter { Calendar.current.isDate($0.date, inSameDayAs: d) } }
        if SearchQuery.matches(q, in: "weight weigh-ins trend scale") { return Array(weights.prefix(5)) }
        if let v = Double(q.replacingOccurrences(of: ",", with: ".")) {                // "175" -> weigh-ins near 175 in your unit
            return weights.filter { abs(prefs.unit.fromKg($0.kg) - v) <= 0.5 }
        }
        return []
    }

    private var compositionResults: [BodyMetricEntry] {
        if let d = date { return metrics.filter { Calendar.current.isDate($0.date, inSameDayAs: d) } }
        let fat = SearchQuery.matches(q, in: "body fat percentage bf"), lean = SearchQuery.matches(q, in: "lean mass muscle")
        guard fat || lean else { return [] }
        return metrics.filter { ($0.kind == .bodyFat && fat) || ($0.kind == .leanMass && lean) }
    }

    private struct SettingHit { let title: String; let symbol: String }
    private var settingsResults: [SettingHit] {
        let index: [(String, String, String)] = [
            ("Units", "ruler", "units pounds kilograms lb kg weight"), ("Goal weight", "flag.checkered", "goal weight lose maintain gain target"),
            ("Daily targets", "target", "daily targets calories protein carbs fat macros"), ("Meal names", "textformat", "meal names rename breakfast lunch dinner snacks"),
            ("USDA API key", "key", "usda api key food data central"), ("Trend smoothing", "slider.horizontal.3", "trend smoothing alpha ewma"),
            ("Several weigh-ins in a day", "list.number", "weigh-ins day earliest average latest multiple"), ("Dampen outliers", "waveform.path", "dampen outliers spikes water"),
            ("Apple Health", "heart.fill", "apple health connect import sync"), ("Weigh-in reminder", "bell", "reminder notification weigh-in morning"),
        ]
        return index.filter { SearchQuery.matches(q, in: $0.0 + " " + $0.2) }.map { SettingHit(title: $0.0, symbol: $0.1) }
    }

    private struct MealHit { let id: String; let day: Date; let meal: Meal; let summary: String; let kcal: Double }
    private var mealResults: [MealHit] {
        let hits: [LogEntry]
        if let d = date { hits = logs.filter { $0.day == Calendar.current.startOfDay(for: d) } }
        else { hits = logs.filter { SearchQuery.matches(q, in: $0.displayName) } }
        let groups = Dictionary(grouping: hits) { "\($0.day.timeIntervalSince1970)|\($0.meal.rawValue)" }
        return groups.values.compactMap { rows -> MealHit? in
            guard let f = rows.first else { return nil }
            // totals for the whole meal that day, not just the matching rows
            let whole = logs.filter { $0.day == f.day && $0.meal == f.meal }
            return MealHit(id: "\(f.day.timeIntervalSince1970)|\(f.meal.rawValue)", day: f.day, meal: f.meal,
                           summary: whole.map(\.displayName).joined(separator: ", "), kcal: whole.totals.kcal)
        }.sorted { $0.day > $1.day }
    }
}

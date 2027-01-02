import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// The Knowledge tab: what you've been eating and why it matters, any ingredient looked up, and the best ways to get a nutrient.
struct KnowledgeView: View {
    private struct Recent: Identifiable {
        var id: String { food.id }
        let food: FoodCandidate
        let times: Int
        let last: Date
        let rated: RatedFood
    }

    @Environment(\.modelContext) private var context
    @State private var query = ""
    @State private var recent: [Recent] = []
    @State private var digest = KnowledgeDigest([])
    @State private var loaded = false
    @State private var detail: FoodDetailTarget?

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty { overview } else { results }
            }
            .searchable(text: $query, prompt: "Look up an ingredient")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .navigationTitle("Knowledge")
            .sheet(item: $detail) { FoodDetailView(target: $0).tallSheet() }
            .task { await load() }
        }
    }

    private var results: some View {
        let hits = IngredientBase.bundled.search(query)
        return Section {
            if hits.isEmpty { Text("Nothing on our list matches. That doesn't make it good or bad.").foregroundStyle(.secondary) }
            ForEach(hits) { e in
                NavigationLink { IngredientPage(entry: e, foods: foods(with: e.id)) } label: { Text(e.name) }
            }
        }
    }

    @ViewBuilder private var overview: some View {
        Section("Best Ways To Get") {
            ForEach(TopNutrient.allCases) { n in
                NavigationLink(n.title) { TopFoodsView(nutrient: n) }
            }
        }
        if !digest.watch.isEmpty {
            Section {
                ForEach(digest.watch) { hit in
                    if let e = IngredientBase.bundled[hit.id] ?? (hit.id == "sugar" ? IngredientBase.bundled["sugar"] : nil) {
                        NavigationLink { IngredientPage(entry: e, foods: hit.foods) } label: { hitRow(hit, tone: .caution) }
                    } else { hitRow(hit, tone: .caution) }
                }
            } header: { Text("Worth Watching") } footer: { Text("From the last 14 days, by how often you had it and how much it matters.") }
        }
        if !digest.good.isEmpty {
            Section("Doing You Good") { ForEach(digest.good) { hitRow($0, tone: .good) } }
        }
        Section("Lately") {
            if !loaded { ProgressView() }
            else if recent.isEmpty { Text("Log some food and it shows up here.").foregroundStyle(.secondary) }
            ForEach(recent) { item in
                Button { detail = FoodDetailTarget(candidate: item.food, meal: FoodRepository.defaultMeal(), day: Calendar.current.startOfDay(for: .now)) } label: {
                    HStack(spacing: 12) {
                        Text(item.rated.score.value.map(String.init) ?? "–").font(Theme.Typography.metric).monospacedDigit().foregroundStyle(item.rated.score.tint).frame(minWidth: 40, alignment: .leading)
                        VStack(alignment: .leading) {
                            Text(item.food.name).lineLimit(2)
                            Text("\(item.rated.score.word) · \(item.times)×").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
        }
    }

    private func hitRow(_ hit: KnowledgeDigest.Hit, tone: IngredientSummary.Tone) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(hit.name)
                Text("\(hit.times)×\(hit.foods.isEmpty ? "" : " in \(hit.foods.prefix(3).joined(separator: ", "))")").font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
        } icon: { Image(systemName: tone.symbol).foregroundStyle(tone.tint) }
    }

    private func foods(with id: String) -> [String] {
        recent.filter { item in item.rated.summary.map { ($0.worth + $0.others).contains { $0.ids.contains(id) } } ?? false }.map(\.food.name)
    }

    /// The last 14 days of the log, each food once, with its score. Labels come from this phone only: nothing is fetched here.
    private func load() async {
        let since = Calendar.current.date(byAdding: .day, value: -14, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day >= since }))) ?? []
        var byFood: [UUID: (item: FoodItem, times: Int, last: Date)] = [:]
        for e in entries {
            guard let f = e.food else { continue }
            var v = byFood[f.id] ?? (f, 0, e.day)
            v.times += 1; v.last = max(v.last, e.day)
            byFood[f.id] = v
        }
        let foods = byFood.values.map { (food: FoodRepository.candidate($0.item), times: $0.times, last: $0.last) }.sorted { $0.last > $1.last }
        var out: [Recent] = []
        for f in foods.prefix(60) {
            let label = await RatedFood.label(for: f.food, online: false)
            out.append(Recent(food: f.food, times: f.times, last: f.last, rated: RatedFood.rate(f.food, label: label)))
        }
        recent = out
        digest = KnowledgeDigest(out.map { r in
            KnowledgeDigest.Eaten(name: r.food.name, times: r.times, score: r.rated.score.value,
                                  ingredients: r.rated.summary.map { ($0.worth + $0.others).flatMap(\.ids) } ?? [])
        })
        loaded = true
    }
}

/// One ingredient: what it is, why it's there, whether it's a concern, how sure anyone is, and where that comes from.
struct IngredientPage: View {
    let entry: IngredientInfo
    let foods: [String]

    var body: some View {
        List {
            Section { Text(entry.why) }
            Section {
                LabeledContent("Concern", value: concern)
                LabeledContent("Evidence", value: entry.evidence.capitalized)
                if !entry.mattersFor.isEmpty {
                    LabeledContent("Matters for", value: entry.mattersFor.map { $0.replacingOccurrences(of: "allergy_", with: "").replacingOccurrences(of: "_", with: " ") }.joined(separator: ", "))
                }
                if let status = entry.status { Text(status).font(.footnote) }
            }
            if !foods.isEmpty {
                Section("Foods You Had With It") { ForEach(foods, id: \.self) { Text($0) } }
            }
            Section("Sources") {
                ForEach(entry.sources, id: \.self) { key in
                    if let s = IngredientBase.bundled.sources[key], let url = URL(string: s.url) {
                        Link(destination: url) { VStack(alignment: .leading) { Text(s.title).font(.subheadline); Text(s.org).font(.footnote).foregroundStyle(.secondary) } }
                    }
                }
            }
        }
        .navigationTitle(entry.name).navigationBarTitleDisplayMode(.inline)
    }

    private var concern: String {
        switch entry.concern {
        case .none: "None at normal amounts"
        case .weak: "Weak evidence"
        case .mixed: "Mixed evidence"
        case .strong: entry.byAmount == true ? "Yes, by amount" : "Strong evidence"
        }
    }
}

/// The five normal foods with the most of a nutrient in one portion, from USDA numbers.
struct TopFoodsView: View {
    let nutrient: TopNutrient
    @State private var ranked: [TopFood.Ranked]?

    var body: some View {
        List {
            Section {
                if let ranked {
                    ForEach(Array(ranked.enumerated()), id: \.element.id) { i, r in
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.headline).foregroundStyle(.secondary).frame(width: 24)
                            VStack(alignment: .leading) {
                                Text(r.food.name)
                                Text("\(r.food.portion) · \(NumFmt.int(r.kcal)) kcal").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(r.amount < 10 ? NumFmt.amount((r.amount * 10).rounded() / 10) : NumFmt.int(r.amount)) \(nutrient.unit)").monospacedDigit().font(.headline)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } else { ProgressView() }
            } footer: {
                Text("From USDA numbers, picked from everyday foods. Your allergies, diet and avoid words from Settings > Food Score are left out.")
            }
        }
        .navigationTitle("Top 5: \(nutrient.title)").navigationBarTitleDisplayMode(.inline)
        .task {
            let index = await FoodSearchHub.shared.engine.index
            ranked = TopFood.best(nutrient, profile: RatedFood.profile) { index?.food(key: $0) }
        }
    }
}

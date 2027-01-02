import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// A food's score with what goes into it, worked out once the label has been found.
struct RatedFood {
    var score: FoodScore
    var summary: IngredientSummary?

    /// The person's allergies, conditions and avoid words, as saved in Settings.
    static var profile: ScoreProfile {
        let list = { (key: String) in
            (SharedStore.defaults.string(forKey: key) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return ScoreProfile(tags: Set(list(SettingsKey.scoreTags)), words: list(SettingsKey.scoreAvoid))
    }

    static func rate(_ food: FoodCandidate, label: LabelDetail?, profile: ScoreProfile = RatedFood.profile) -> RatedFood {
        let score = FoodScorer.score(ScoreInput(food: food, label: label), profile: profile)
        let summary = label?.ingredients.flatMap { $0.isEmpty ? nil : IngredientSummary(label: $0, tags: profile.tags) }
        return RatedFood(score: score, summary: summary)
    }

    /// The label on this phone, or for a scanned product without one, asked from the food databases once and kept.
    static func label(for food: FoodCandidate, online: Bool = true) async -> LabelDetail? {
        let engine = await FoodSearchHub.shared.engine
        if let l = engine.index?.labelDetail(for: food) { return l }
        guard online, let code = food.barcode, !code.isEmpty, food.source == .off || food.source == .usda,
              let found = await FoodSearchService.shared.lookup(barcode: code, usdaKey: SharedStore.usdaKey), found.label != nil else { return nil }
        engine.index?.cache([found])
        return found.label
    }
}

extension FoodScore {
    /// Never colour alone: every use of it sits next to the number and the word.
    var tint: Color {
        if avoidReason != nil { return Theme.Palette.recoveryLow }
        guard let value, label != nil else { return .secondary }
        return value >= 80 ? .calories : value >= 60 ? .primary : value >= 40 ? .carbs : .caloriesOver
    }
    var word: String { basicNote != nil && avoidReason == nil ? "Cooking basic" : label?.rawValue ?? "Not enough info" }
}

extension IngredientSummary.Tone {
    var symbol: String {
        switch self { case .good: "checkmark.circle.fill"; case .caution: "exclamationmark.circle.fill"; case .bad: "xmark.octagon.fill"; case .plain: "circle" }
    }
    var tint: Color {
        switch self { case .good: .calories; case .caution: .caloriesOver; case .bad: Theme.Palette.recoveryLow; case .plain: .secondary }
    }
}

struct IngredientLineRow: View {
    let line: IngredientSummary.Line
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title).font(.subheadline.weight(.semibold))
                Text(line.detail).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: line.tone.symbol).foregroundStyle(line.tone.tint) }
        .accessibilityElement(children: .combine)
    }
}

/// The score and ingredient sections on a food's page.
struct ScoreSections: View {
    let food: FoodCandidate
    @State private var rated: RatedFood?
    @State private var showWhy = false

    var body: some View {
        Group {
            Section {
                if let s = rated?.score {
                    Button { showWhy = true } label: { ScoreRow(score: s) }.foregroundStyle(.primary)
                    if let why = s.avoidReason { Label(why, systemImage: "xmark.octagon.fill").foregroundStyle(Theme.Palette.recoveryLow) }
                    if let note = s.basicNote { Text(note).font(.footnote).foregroundStyle(.secondary) }
                } else {
                    HStack { ProgressView(); Text("Checking the label…").foregroundStyle(.secondary) }
                }
            }
            if let summary = rated?.summary {
                Section(summary.headline) {
                    ForEach(summary.worth) { IngredientLineRow(line: $0) }
                    if !summary.others.isEmpty {
                        NavigationLink("The other \(summary.others.count)") {
                            List(summary.others) { IngredientLineRow(line: $0) }.navigationTitle("Ingredients").navigationBarTitleDisplayMode(.inline)
                        }
                    }
                }
            }
        }
        .task(id: food.id) {
            let label = await RatedFood.label(for: food)
            rated = RatedFood.rate(food, label: label)
        }
        .sheet(isPresented: $showWhy) { if let s = rated?.score { ScoreWhyView(score: s, name: food.name).shortSheet() } }
    }
}

struct ScoreRow: View {
    let score: FoodScore
    var body: some View {
        HStack(spacing: 12) {
            Text(score.value.map(String.init) ?? "–").font(Theme.Typography.metric).monospacedDigit().foregroundStyle(score.tint)
                .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(score.word).font(.headline)
                Text(score.value == nil ? "No ingredient list for this food" : "Food score · \(score.confidence.rawValue) confidence")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Everything that raised or lowered the number.
struct ScoreWhyView: View {
    let score: FoodScore
    let name: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section { ScoreRow(score: score) }
                if !score.reasons.isEmpty {
                    Section("Why") {
                        ForEach(Array(score.reasons.enumerated()), id: \.offset) { _, r in
                            LabeledContent(r.text) {
                                if r.points != 0 { Text(r.points > 0 ? "+\(r.points)" : "\(r.points)").monospacedDigit().foregroundStyle(r.points > 0 ? Color.calories : Color.caloriesOver) }
                            }
                        }
                    }
                }
                if !score.unrecognised.isEmpty {
                    Section("Not on our list") { Text(score.unrecognised.joined(separator: ", ")) }
                }
                Section {} footer: {
                    Text("60% ingredients and processing, 40% nutrients, then limits. Every food goes through the same rules. A score can't promise a food is safe for you: labels and databases miss things.")
                }
            }
            .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// "Fits your goal" is its own line, apart from the score.
struct FitsTodayLine: View {
    let kcal: Double
    let day: Date
    @Query private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]

    init(kcal: Double, day: Date) {
        self.kcal = kcal; self.day = day
        let d = Calendar.current.startOfDay(for: day)
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == d })
    }

    var body: some View {
        if let target = targets.current(on: day) {
            let left = target.kcal - entries.totals.kcal
            Text(kcal <= left ? "Fits your day: \(NumFmt.int(left)) kcal left, this uses \(NumFmt.int(kcal))."
                              : left > 0 ? "Goes \(NumFmt.int(kcal - left)) kcal over today's target." : "You're already at today's target.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// Settings > Food Score: allergies, conditions and a personal avoid list.
struct ScoreSettingsView: View {
    @AppStorage(SettingsKey.scoreTags, store: SharedStore.defaults) private var tags = ""
    @AppStorage(SettingsKey.scoreAvoid, store: SharedStore.defaults) private var avoid = ""

    private static let allergies: [(String, String)] = [
        ("allergy_milk", "Milk"), ("allergy_egg", "Egg"), ("allergy_peanut", "Peanut"), ("allergy_tree_nut", "Tree nuts"),
        ("allergy_soy", "Soy"), ("allergy_wheat", "Wheat"), ("allergy_fish", "Fish"), ("allergy_shellfish", "Shellfish"), ("allergy_sesame", "Sesame")]
    private static let conditions: [(String, String)] = [
        ("celiac", "Celiac disease"), ("pku", "PKU"), ("sulfite_sensitive", "Sulfite sensitivity"), ("lactose_intolerance", "Lactose intolerance"),
        ("diabetes", "Diabetes"), ("high_blood_pressure", "High blood pressure"), ("heart_disease", "Heart disease"), ("kidney_disease", "Kidney disease"),
        ("ibs", "IBS"), ("asthma", "Asthma"), ("pregnancy", "Pregnancy"), ("caffeine_sensitive", "Caffeine sensitivity"), ("vegetarian", "Vegetarian"), ("vegan", "Vegan")]

    private func binding(_ tag: String) -> Binding<Bool> {
        Binding(get: { tags.split(separator: ",").contains(Substring(tag)) }, set: { on in
            var set = tags.split(separator: ",").map(String.init).filter { $0 != tag }
            if on { set.append(tag) }
            tags = set.joined(separator: ",")
        })
    }

    var body: some View {
        Form {
            Section { ForEach(Self.allergies, id: \.0) { Toggle($0.1, isOn: binding($0.0)) } } header: { Text("Allergies") } footer: {
                Text("A food with one of these scores 5 and says Avoid. Always check the label yourself.")
            }
            Section { ForEach(Self.conditions, id: \.0) { Toggle($0.1, isOn: binding($0.0)) } } header: { Text("About You") } footer: {
                Text("Celiac, PKU and sulfite sensitivity mark foods Avoid. The others point out ingredients that matter for you.")
            }
            Section { TextField("pork, gelatin, red 40", text: $avoid, axis: .vertical).textInputAutocapitalization(.never) } header: { Text("Always Avoid") } footer: {
                Text("Words to look for in ingredient lists, separated by commas.")
            }
        }
        .keyboardDone()
        .navigationTitle("Food Score").navigationBarTitleDisplayMode(.inline)
    }
}

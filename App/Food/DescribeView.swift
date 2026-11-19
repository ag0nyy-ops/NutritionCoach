import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
// The simulator's older iOS runtime lacks a Foundation Models symbol the 27.3 SDK links, which aborts at launch;
// on a device (and the matching simulator runtime) this is the on-device parser.
#if canImport(FoundationModels) && !targetEnvironment(simulator)
import FoundationModels
#endif

/// Apple's on-device model when this iPhone has it; otherwise the rule-based parser.
enum DescribeParsing {
    static var onDeviceAvailable: Bool {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// - Returns: the items and whether the on-device model produced them.
    static func parse(_ text: String) async -> (items: [ParsedFoodItem], onDevice: Bool) {
        #if canImport(FoundationModels) && !targetEnvironment(simulator)
        if onDeviceAvailable, let items = try? await parseOnDevice(text), !items.isEmpty { return (items, true) }
        #endif
        return (DescribeParser.parse(text), false)
    }

    #if canImport(FoundationModels) && !targetEnvironment(simulator)
    @Generable struct GeneratedItem {
        @Guide(description: "The food to search for, without quantity or unit, singular, e.g. 'chicken breast' or 'jasmine rice'")
        var name: String
        @Guide(description: "How many units. 2 for '2 chicken breasts', 1 for 'a cup'")
        var quantity: Double
        @Guide(description: "Exactly one of: gram, ounce, pound, cup, tablespoon, teaspoon, milliliter, fluidOunce, slice, piece, serving. Empty when counting the food itself (2 chicken breasts, 3 eggs).")
        var unit: String
    }
    @Generable struct GeneratedMeal { var items: [GeneratedItem] }

    private static func parseOnDevice(_ text: String) async throws -> [ParsedFoodItem] {
        let session = LanguageModelSession(instructions: "Split a description of food someone ate into separate foods. Give each food's plain name, quantity and unit. Do not invent foods.")
        let r = try await session.respond(to: text, generating: GeneratedMeal.self)
        return r.content.items.compactMap { g in
            let name = g.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return ParsedFoodItem(query: name, quantity: g.quantity > 0 ? g.quantity : 1, unit: DescribedUnit(rawValue: g.unit))
        }
    }
    #endif
}

struct DescribedRow: Identifiable {
    let id = UUID()
    var item: ParsedFoodItem
    var match: FoodCandidate?
    var alternates: [FoodCandidate]
    var grams: Double
    var estimated: Bool
    var include = true
    var prep: FoodState = .none
    var confidence: String
    /// Set when no database entry exists and the model's own numbers are being used (always labelled "AI estimate").
    var isAI = false
    var aiNutrition: Nutrition?
    var dot: Color = .green
    var nutrition: Nutrition {
        if let m = match { return Cooking.per100g(m.per100g, from: m.state, to: prep, yield: m.cookedYield).forGrams(grams) }
        return aiNutrition ?? Nutrition()
    }
    var hasNumbers: Bool { match != nil || aiNutrition != nil }
}

struct DescribeView: View {
    let meal: Meal
    let day: Date
    /// Photo flow: rows already resolved, so the text box is hidden.
    var preloaded: [DescribedRow]?
    var note: String?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Environment(AppRouter.self) private var router
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    #if DEBUG
    @State private var text = DebugLaunch.describeText ?? ""
    #else
    @State private var text = ""
    #endif
    @State private var rows: [DescribedRow] = []
    private var isPhoto: Bool { preloaded != nil }
    @State private var working = false
    @State private var onDevice = false
    @State private var editing: DescribedRow?
    @State private var saved = false
    @FocusState private var focused: Bool

    private var included: [DescribedRow] { rows.filter { $0.include && $0.hasNumbers } }
    private var total: Double { included.reduce(0) { $0 + $1.nutrition.kcal } }

    var body: some View {
        StackIfNeeded {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let note { Label(note, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4) }
                    if !isPhoto {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Type or dictate what you ate").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 4)
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("2 chicken breasts, a cup of jasmine rice and a premier shake", text: $text, axis: .vertical)
                                .lineLimit(3...6).font(.title3).focused($focused)
                            Label(onDevice ? "Parsed on-device" : "Parsed with simple rules",
                                  systemImage: onDevice ? "sparkles" : "text.magnifyingglass")
                                .font(.footnote.weight(.semibold)).foregroundStyle(onDevice ? .purple : .secondary)
                        }
                        .foodCard(padding: 14)
                    }
                    }

                    if rows.isEmpty {
                        Text(working ? "Reading…" : "Describe a meal and the foods show up here.").font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 20)
                    } else {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Found \(rows.count) \(rows.count == 1 ? "Item" : "Items")").font(.title3.weight(.bold)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(NumFmt.grouped(total)) kcal").font(.system(.headline)).monospacedDigit()
                        }
                        .padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                                row(r, index: i)
                                if i < rows.count - 1 { Divider() }
                            }
                        }
                        .padding(.leading, 16)
                        .background(Color.card, in: .rect(cornerRadius: 20))
                        Text("Tap an item to fix the match or the amount. Amounts are best guesses — weigh when you can.")
                            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 100)
            }
            .background(Color.page)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isPhoto ? "Review Photo" : "Describe Food").navigationBarTitleDisplayMode(.inline)
            .toolbar { if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) } } }
            .safeAreaInset(edge: .bottom) {
                Button(action: addAll) {
                    Text(included.isEmpty ? "Add to \(meal.name)" : "Add \(included.count) \(included.count == 1 ? "Item" : "Items") to \(meal.name)").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(.actionGreen).controlSize(.extraLarge).disabled(included.isEmpty)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .task(id: text) { if !isPhoto { await analyze() } }
            .sheet(item: $editing) { r in
                DescribeMatchEditor(row: r) { updated in
                    if let i = rows.firstIndex(where: { $0.id == updated.id }) { rows[i] = updated }
                }
            }
            .onAppear { if let p = preloaded { rows = p; onDevice = true } else { focused = true } }
            .sensoryFeedback(.success, trigger: saved)
        }
    }

    private func row(_ r: DescribedRow, index: Int) -> some View {
        HStack(spacing: 12) {
            Button {
                rows[index].include.toggle()
            } label: {
                Image(systemName: r.include ? "checkmark" : "").font(.caption.weight(.heavy)).foregroundStyle(.white).frame(width: 26, height: 26)
                    .background(r.include ? Color.green : Color.clear, in: Circle())
                    .overlay { if !r.include { Circle().stroke(Color(.systemGray2), lineWidth: 2) } }
            }
            .buttonStyle(.plain).accessibilityLabel(r.include ? "Exclude \(r.match?.name ?? r.item.query)" : "Include \(r.match?.name ?? r.item.query)")
            Button { editing = r } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.match?.name ?? (r.isAI ? r.item.query.capitalized : "No match for “\(r.item.query)”")).font(.body).lineLimit(1)
                        Text(amountText(r)).font(.footnote).foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            if isPhoto { Circle().fill(r.dot).frame(width: 8, height: 8).accessibilityHidden(true) }
                            Text(r.confidence).font(.caption).foregroundStyle(r.isAI ? Color.orange : Color.secondary.opacity(0.8)).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(r.hasNumbers ? NumFmt.int(r.nutrition.kcal) : "—").font(.system(.body, weight: .semibold)).foregroundStyle(.secondary)
                        if r.isAI && r.hasNumbers { Text("AI estimate").font(.caption2.weight(.semibold)).foregroundStyle(.orange) }
                    }
                }
                .padding(.vertical, 10).padding(.trailing, 16).contentShape(Rectangle())
                .opacity(r.include ? 1 : 0.45)
            }
            .buttonStyle(.plain)
        }
    }

    private func amountText(_ r: DescribedRow) -> String {
        let g = "\(NumFmt.int(r.grams)) g\(r.estimated ? " (estimate)" : "")"
        switch r.item.unit {
        case .gram? where isPhoto: return g
        case .cup?: return "\(NumFmt.amount(r.item.quantity)) cup · \(g)"
        case nil: return r.item.quantity == 1 ? g : "\(NumFmt.amount(r.item.quantity)) \(r.item.query) · \(g)"
        default: return g
        }
    }

    // MARK: matching

    /// Parse (debounced), then match each item: your library first, then the online databases.
    private func analyze() async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { rows = []; return }
        working = true
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        let parsed = await DescribeParsing.parse(t)
        let matcher = MealMatcher(library: library)
        var out: [DescribedRow] = []
        for item in parsed.items {
            if Task.isCancelled { return }
            out.append(await matcher.row(for: item))
        }
        guard !Task.isCancelled else { return }
        rows = out; onDevice = parsed.onDevice; working = false
    }

    private func addAll() {
        for r in included {
            guard let c = r.match else {
                // no database entry: log the model's guess as a Quick Add, named and labelled as an AI estimate
                if let n = r.aiNutrition {
                    let e = FoodRepository.quickAdd(n, meal: meal, day: day, context: context)
                    e.title = r.item.query.capitalized; e.sourceName = "AI estimate"; try? context.save()
                    router.addedCount += 1
                }
                continue
            }
            let food = FoodRepository.upsert(c, context: context)
            FoodRepository.log(food: food, grams: r.grams, prep: r.prep, unit: .grams, amount: r.grams, meal: meal, day: day, context: context)
            router.addedCount += 1
        }
        saved.toggle(); dismiss()
    }
}

/// Fix a Describe match: pick a different food from the alternates (or search), and set the weight.
private struct DescribeMatchEditor: View {
    let row: DescribedRow
    let onDone: (DescribedRow) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DescribedRow
    @State private var gramsText: String
    @State private var model = FoodSearchModel()

    init(row: DescribedRow, onDone: @escaping (DescribedRow) -> Void) {
        self.row = row; self.onDone = onDone
        _draft = State(initialValue: row); _gramsText = State(initialValue: NumFmt.amount(row.grams))
    }

    private var choices: [FoodCandidate] {
        model.query.count >= 2 ? model.results(local: []) : draft.alternates
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Amount") { NumberRow(label: "Weight", text: $gramsText, unit: "g") }
                Section(model.query.count >= 2 ? "Search results" : "Best matches for “\(draft.item.query)”") {
                    ForEach(choices) { c in
                        Button {
                            draft.match = c; draft.confidence = "\(c.source.label) · your pick"
                            draft.prep = c.canSwitchPrep ? c.state : .none
                            draft.estimated = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading) { Text(c.name); Text("\(c.source.label) · \(NumFmt.int(c.per100g.kcal)) kcal / 100 g").font(.footnote).foregroundStyle(.secondary) }
                                Spacer()
                                if draft.match?.dedupeKeys == c.dedupeKeys { Image(systemName: "checkmark").foregroundStyle(.green) }
                            }
                        }.foregroundStyle(.primary)
                    }
                }
            }
            .searchable(text: $model.query, prompt: "Search for a different food")
            .task(id: model.query) { await model.fetch() }
            .navigationTitle("Fix Match").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        if let g = parseNumber(gramsText), g > 0 { draft.grams = g; draft.estimated = false }
                        onDone(draft); dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}

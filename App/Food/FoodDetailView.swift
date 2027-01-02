import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// What the detail sheet is for: adding a food to a meal, or editing a logged entry.
struct FoodDetailTarget: Identifiable, Hashable {
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    let id = UUID()
    var candidate: FoodCandidate?
    var entry: LogEntry?
    var meal: Meal
    var day: Date
    var fromSearch = false
    /// What was logged last time for this food (prefills the amount, so logging again is one tap).
    var lastPortion: Portion?
    var lastPrep: FoodState?
    /// An amount typed in front of the search ("2 eggs"): wins over the last portion.
    var applied: AppliedQuantity?
    var onAdded: ((LogEntry) -> Void)?

    init(candidate: FoodCandidate, meal: Meal, day: Date, fromSearch: Bool = false, lastPortion: Portion? = nil, lastPrep: FoodState? = nil,
         applied: AppliedQuantity? = nil, onAdded: ((LogEntry) -> Void)? = nil) {
        self.candidate = candidate; self.meal = meal; self.day = day; self.fromSearch = fromSearch
        self.lastPortion = lastPortion; self.lastPrep = lastPrep; self.applied = applied; self.onAdded = onAdded
    }
    init(entry: LogEntry) { self.entry = entry; self.meal = entry.meal; self.day = entry.day }
}

struct FoodDetailView: View {
    @ScaledMetric(relativeTo: .body) private var amountFieldMax: CGFloat = 96          // the amount field grows with the text
    let target: FoodDetailTarget
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Environment(AppRouter.self) private var router

    private let food: FoodCandidate
    /// The household servings the unit picker offers (the food's own first, then the source's other portions). Empty for a per-100 g food.
    private let servings: [Serving]
    /// The serving that "servings" count right now.
    @State private var serving: Serving
    @State private var unit: PortionUnit
    @State private var amountText: String
    @State private var prep: FoodState
    @State private var meal: Meal
    @State private var favorite: Bool
    @State private var saved = false
    @FocusState private var amountFocused: Bool
    @State private var confirmRemove = false
    /// The menu year of the bundled chain menus, for a chain's own menu item.
    @State private var menuYear: Int?
    @State private var editAsCustom = false
    @State private var editBurger = false

    init(target: FoodDetailTarget) {
        self.target = target
        var c = target.candidate ?? FoodCandidate(name: "Food", source: .custom, per100g: Nutrition())
        var portion: Portion, prep: FoodState
        var serving: Serving
        if let e = target.entry, let f = e.food {
            c = FoodRepository.candidate(f); serving = c.serving
            // servings are counted against the food's current serving, so the entry's weight never changes by opening it
            portion = e.unit == .servings ? Portion(.servings, e.grams / max(serving.grams, 0.01)) : Portion(e.unit, e.amount > 0 ? e.amount : e.grams)
            prep = e.prep == .none ? f.state : e.prep
        } else {
            serving = c.serving
            if let a = target.applied { portion = Portion(a.unit, a.amount); if a.unit == .servings { serving = a.serving } }
            else { portion = target.lastPortion ?? c.defaultPortion }
            prep = target.lastPrep ?? c.state            // the state the food's own numbers and serving describe
        }
        if serving.isPer100g, portion.unit == .servings { portion = Portion(.grams, portion.amount * 100) }      // no serving from the source: count grams
        if c.servings.isEmpty, c.localID != nil { c.servings = FoodSearchHub.shared.alternateServings(for: c) }      // a saved food keeps only one serving: ask the index for the rest
        var seen = Set<String>()
        servings = ([serving, c.serving] + c.servings).filter { !$0.isPer100g && $0.grams > 0 && seen.insert($0.label).inserted }
        food = c
        _serving = State(initialValue: serving)
        _unit = State(initialValue: portion.unit)
        _amountText = State(initialValue: NumFmt.amount(portion.amount))
        _prep = State(initialValue: prep)
        _meal = State(initialValue: target.meal)
        _favorite = State(initialValue: c.isFavorite)
    }

    // MARK: derived

    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var grams: Double { Portion(unit, amount).grams(servingGrams: serving.grams) }
    private var per100: Nutrition { Cooking.per100g(food.per100g, from: food.state, to: prep, yield: food.cookedYield) }
    private var n: Nutrition { per100.forGrams(grams) }
    /// Listed nutrients for this amount (absent = not listed), following raw/cooked.
    private var panelAmounts: NutrientAmounts {
        NutrientMath.scaled(food.micros, by: grams / 100 * Cooking.massFactor(from: food.state, to: prep, yield: food.cookedYield))
    }
    private var isEdit: Bool { target.entry != nil }
    private enum UnitChoice: Hashable { case serving(Int), grams, ounces }
    private var choice: UnitChoice {
        switch unit { case .grams: .grams; case .ounces: .ounces; case .servings: .serving(servings.firstIndex(of: serving) ?? 0) }
    }
    /// What the number counts, next to the field: "slices", "g", or "× 3 oz" when one serving is itself several units.
    private var unitWord: String {
        switch unit {
        case .grams: "g"
        case .ounces: "oz"
        case .servings: abs(serving.quantity - 1) < 0.001 ? serving.amountText(amount).drop { $0.isNumber || " ./".contains($0) }.description : "× \(serving.amountText(1))"
        }
    }

    var body: some View {
        StackIfNeeded {
            ScrollViewReader { proxy in
            List {
                Section {
                    VStack(spacing: 6) {
                        Text(food.name).font(.headline).multilineTextAlignment(.center)
                        Text(food.isWeightless ? "\(food.brand.isEmpty ? food.source.longLabel : food.brand) · \(serving.amountText(amount))" : "\(food.source.longLabel) · \(NumFmt.int(grams)) g\(prepWord)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(NumFmt.int(n.kcal)).font(Theme.Typography.metricHero).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            Text("kcal").font(Theme.Typography.metricMedium).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        HStack(spacing: 8) { macro("Protein", n.protein, .protein); macro("Carbs", n.carbs, .carbs); macro("Fat", n.fat, .fat) }
                        if !isEdit, food.source == .restaurant, ChainMenuStore.burgerMenu(brand: food.brand, itemName: food.name) != nil {
                            Button("Edit", systemImage: "slider.horizontal.3") { editBurger = true }.buttonStyle(.bordered).padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
                if !isEdit { Section { FitsTodayLine(kcal: n.kcal, day: target.day) } }
                ScoreSections(food: food)
                amountSection
                if food.source == .restaurant {                                   // a chain's published menu numbers (MenuStat), which are a snapshot of one year
                    Section {
                        if !isEdit { Button("Edit Values as My Food", systemImage: "square.and.pencil") { editAsCustom = true } }
                    } footer: {
                        Text(food.externalID?.hasPrefix("ch-est-") == true
                             ? "Estimated values, not published by the restaurant."
                             : (menuYear.map { "Menu data from \(String($0)), may differ. " } ?? "Menu data may differ from today's menu. ")
                             + (isEdit ? "" : "If the restaurant lists different numbers now, edit them and the item is saved to My Foods."))
                    }
                }
                Section {
                    NutrientPanelView(macros: n, amounts: panelAmounts, showMacros: false).id("panel")
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if isEdit {
                    Section { Button("Remove from Log", role: .destructive) { confirmRemove = true } }
                }
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            #if DEBUG
            .onAppear { if DebugLaunch.scrollTo == "panel" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { proxy.scrollTo("panel", anchor: .top) } } }
            #endif
            }
            .keyboardDone()
            .navigationTitle(isEdit ? "Edit Entry" : "Add Food").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) } }
                ToolbarItem(placement: .primaryAction) {
                    Button(favorite ? "Remove from favorites" : "Add to favorites", systemImage: favorite ? "star.fill" : "star") { toggleFavorite() }
                        .tint(.yellow)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Text(isEdit ? "Save" : "Add to \(meal.name)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.healthPrimary)
                .disabled(amount <= 0)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .sensoryFeedback(.success, trigger: saved)
            .task { if food.source == .restaurant { menuYear = await FoodSearchHub.shared.engine.index?.menuDataYear } }
            .sheet(isPresented: $editBurger) {
                if let m = ChainMenuStore.burgerMenu(brand: food.brand, itemName: food.name) {
                    BurgerEditView(menu: m, itemName: food.name, fallback: n, meal: meal, day: target.day).presentationDetents([.large])
                }
            }
            .sheet(isPresented: $editAsCustom) {
                // the item as the chain published it, ready to correct; saving makes a custom food under the same restaurant and closes this sheet
                let s = food.serving
                CustomFoodForm(prefill: CustomFoodPrefill(name: food.name, brand: food.brand, servingGrams: s.isWeightless ? nil : s.grams,
                                                          servingText: s.label.split(separator: "(").first.map { $0.trimmingCharacters(in: .whitespaces) },
                                                          perServing: food.per100g.forGrams(s.grams), restaurantItem: true),
                               meal: meal, day: target.day, onSaved: { dismiss() })
                .startsOwnStack().tallSheet()
            }
            .confirmationDialog("Remove this entry?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove from Log", role: .destructive) { remove() }
            }
        }
    }

    private var prepWord: String { food.canSwitchPrep ? (prep == .raw ? " raw" : prep == .cooked ? " cooked" : "") : "" }

    // MARK: cards

    private func macro(_ name: String, _ v: Double, _ color: Color) -> some View {
        VStack(spacing: 1) {
            Text(NumFmt.g(v)).font(Theme.Typography.metric).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var amountSection: some View {
        Section {
            Stepper(onIncrement: { setAmount(amount + Portion.step(unit, amount: amount, up: true)) },
                    onDecrement: { let s = Portion.step(unit, amount: amount, up: false); setAmount(max(s, amount - s)) }) {
                LabeledContent("Amount") {
                    HStack(spacing: 6) {
                        TextField("0", text: $amountText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($amountFocused).monospacedDigit()
                            .frame(minWidth: 56, maxWidth: amountFieldMax).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: Theme.Radius.chip))        // reads as an input, not a label
                        Text(unitWord).foregroundStyle(.secondary).lineLimit(1).accessibilityIdentifier("amountUnit")
                    }
                }
            }
            .accessibilityIdentifier("amountStepper")
            Picker("Unit", selection: Binding(get: { choice }, set: changeUnit)) {
                ForEach(servings.indices, id: \.self) { Text(servings[$0].label).tag(UnitChoice.serving($0)) }
                if !food.isWeightless { Text("Grams").tag(UnitChoice.grams); Text("Ounces").tag(UnitChoice.ounces) }      // no weight was published: the item is the only unit
            }
            if food.canSwitchPrep {
                Picker("Weighed", selection: $prep) { Text("Raw").tag(FoodState.raw); Text("Cooked").tag(FoodState.cooked) }
            }
            Picker("Meal", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) } }
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                if food.isWeightless { Text("Nutrition is per item as the restaurant published it; no weight was listed.") }
                else if servings.isEmpty { Text("Per 100 g: this food's source lists no serving size.") }
                else if unit == .servings { Text("\(serving.label): \(NumFmt.amount(grams)) g for this amount. Changing the unit never changes the nutrition per gram.") }
                if food.canSwitchPrep { Text(prep == .raw ? "Nutrition for the weight before cooking." : "Nutrition for the weight after cooking.") }
            }
        }
    }

    // MARK: actions

    private func setAmount(_ v: Double) { amountText = NumFmt.amount((v * 100).rounded() / 100) }

    /// Switching to grams or ounces keeps the same weight of food; switching between household servings starts at one of the new serving.
    private func changeUnit(_ new: UnitChoice) {
        let g = grams
        switch new {
        case .grams: unit = .grams
        case .ounces: unit = .ounces
        case .serving(let i):
            let wasServings = unit == .servings
            serving = servings[i]; unit = .servings
            if wasServings { amountText = "1"; return }
        }
        amountText = NumFmt.amount(Portion.snapped(grams: g, to: unit, servingGrams: serving.grams))
    }

    private func toggleFavorite() {
        let item = FoodRepository.upsert(food, context: context)
        item.isFavorite.toggle(); favorite = item.isFavorite
        try? context.save()
    }

    private func save() {
        guard amount > 0 else { return }
        amountFocused = false
        let servings = unit == .servings ? amount : nil
        if let e = target.entry {
            if unit == .servings, let f = e.food { FoodRepository.useServing(serving, for: f) }
            e.grams = grams; e.amount = amount; e.unit = unit; e.servings = servings; e.prep = food.canSwitchPrep ? prep : .none; e.meal = meal
            try? context.save()
            FoodRepository.syncToHealth(e)
        } else {
            let item = FoodRepository.upsert(food, context: context)
            if unit == .servings { FoodRepository.useServing(serving, for: item) }          // the serving you pick is the one this food offers next time
            let e = FoodRepository.log(food: item, grams: grams, servings: servings, prep: food.canSwitchPrep ? prep : .none,
                                       unit: unit, amount: amount, meal: meal, day: target.day, context: context)
            if target.fromSearch { router.addedCount += 1 }
            target.onAdded?(e)
        }
        saved.toggle()
        dismiss()
    }

    private func remove() {
        if let e = target.entry { FoodRepository.removeFromHealth(e); context.delete(e); try? context.save() }
        dismiss()
    }
}

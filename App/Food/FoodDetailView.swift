import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// What the detail sheet is for: adding a food to a meal, or editing a logged entry.
struct FoodDetailTarget: Identifiable {
    let id = UUID()
    var candidate: FoodCandidate?
    var entry: LogEntry?
    var meal: Meal
    var day: Date
    var fromSearch = false
    /// What was logged last time for this food (prefills the amount, so logging again is one tap).
    var lastPortion: Portion?
    var lastPrep: FoodState?
    var onAdded: ((LogEntry) -> Void)?

    init(candidate: FoodCandidate, meal: Meal, day: Date, fromSearch: Bool = false, lastPortion: Portion? = nil, lastPrep: FoodState? = nil,
         onAdded: ((LogEntry) -> Void)? = nil) {
        self.candidate = candidate; self.meal = meal; self.day = day; self.fromSearch = fromSearch
        self.lastPortion = lastPortion; self.lastPrep = lastPrep; self.onAdded = onAdded
    }
    init(entry: LogEntry) { self.entry = entry; self.meal = entry.meal; self.day = entry.day }
}

struct FoodDetailView: View {
    let target: FoodDetailTarget
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router

    private let food: FoodCandidate
    @State private var unit: PortionUnit
    @State private var amountText: String
    @State private var prep: FoodState
    @State private var meal: Meal
    @State private var favorite: Bool
    @State private var saved = false
    @FocusState private var amountFocused: Bool
    @State private var confirmRemove = false

    init(target: FoodDetailTarget) {
        self.target = target
        var c = target.candidate ?? FoodCandidate(name: "Food", source: .custom, per100g: Nutrition())
        var portion: Portion, prep: FoodState
        if let e = target.entry, let f = e.food {
            c = FoodRepository.candidate(f); portion = Portion(e.unit, e.amount > 0 ? e.amount : e.grams); prep = e.prep == .none ? f.state : e.prep
        } else {
            portion = target.lastPortion ?? (c.servingGrams == 100 ? Portion(.grams, 100) : Portion(.servings, 1))
            prep = target.lastPrep ?? (c.canSwitchPrep && Cooking.defaultsToRaw(c.name) ? .raw : c.state)
        }
        food = c
        _unit = State(initialValue: portion.unit)
        _amountText = State(initialValue: NumFmt.amount(portion.amount))
        _prep = State(initialValue: prep)
        _meal = State(initialValue: target.meal)
        _favorite = State(initialValue: c.isFavorite)
    }

    // MARK: derived

    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var grams: Double { Portion(unit, amount).grams(servingGrams: food.servingGrams) }
    private var per100: Nutrition { Cooking.per100g(food.per100g, from: food.state, to: prep, yield: food.cookedYield) }
    private var n: Nutrition { per100.forGrams(grams) }
    /// Listed nutrients for this amount (absent = not listed), following raw/cooked.
    private var panelAmounts: NutrientAmounts {
        NutrientMath.scaled(food.micros, by: grams / 100 * Cooking.massFactor(from: food.state, to: prep, yield: food.cookedYield))
    }
    private var isEdit: Bool { target.entry != nil }
    private var step: Double { unit == .grams ? 10 : (unit == .ounces ? 1 : 0.5) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            List {
                Section {
                    VStack(spacing: 6) {
                        Text(food.name).font(.headline).multilineTextAlignment(.center)
                        Text("\(food.source.longLabel) · \(NumFmt.int(grams)) g\(prepWord)").font(.subheadline).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(NumFmt.int(n.kcal)).font(.system(.largeTitle, weight: .semibold)).monospacedDigit()
                            Text("kcal").font(.system(.title3, weight: .semibold)).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) { macro("Protein", n.protein, .protein); macro("Carbs", n.carbs, .carbs); macro("Fat", n.fat, .fat) }
                    }
                    .frame(maxWidth: .infinity)
                }
                amountSection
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
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) }
                ToolbarItem(placement: .primaryAction) {
                    Button(favorite ? "Remove from favorites" : "Add to favorites", systemImage: favorite ? "star.fill" : "star") { toggleFavorite() }
                        .tint(.yellow)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Text(isEdit ? "Save" : "Add to \(meal.name)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(.actionGreen).controlSize(.extraLarge)
                .disabled(amount <= 0)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .sensoryFeedback(.success, trigger: saved)
            .confirmationDialog("Remove this entry?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove from Log", role: .destructive) { remove() }
            }
        }
    }

    private var prepWord: String { food.canSwitchPrep ? (prep == .raw ? " raw" : prep == .cooked ? " cooked" : "") : "" }

    // MARK: cards

    private func macro(_ name: String, _ v: Double, _ color: Color) -> some View {
        VStack(spacing: 1) {
            Text(NumFmt.g(v)).font(.system(.title2, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var amountSection: some View {
        Section {
            Stepper(onIncrement: { setAmount(amount + step) }, onDecrement: { setAmount(max(step, amount - step)) }) {
                LabeledContent("Amount") {
                    HStack(spacing: 6) {
                        TextField("0", text: $amountText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($amountFocused).monospacedDigit()
                            .frame(minWidth: 56, maxWidth: 96).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))        // reads as an input, not a label
                        Text(unit == .grams ? "g" : unit == .ounces ? "oz" : "serving").foregroundStyle(.secondary)
                    }
                }
            }
            Picker("Unit", selection: Binding(get: { unit }, set: changeUnit)) {
                Text("Grams").tag(PortionUnit.grams); Text("Ounces").tag(PortionUnit.ounces); Text("Servings").tag(PortionUnit.servings)
            }
            if food.canSwitchPrep {
                Picker("Weighed", selection: $prep) { Text("Raw").tag(FoodState.raw); Text("Cooked").tag(FoodState.cooked) }
            }
            Picker("Meal", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) } }
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                if unit == .servings { Text("1 serving = \(NumFmt.int(food.servingGrams)) g (\(food.servingLabel))") }
                if food.canSwitchPrep { Text(prep == .raw ? "Nutrition for the weight before cooking." : "Nutrition for the weight after cooking.") }
            }
        }
    }

    // MARK: actions

    private func setAmount(_ v: Double) { amountText = NumFmt.amount((v * 10).rounded() / 10) }

    /// Switching units keeps the same weight of food, shown in the new unit.
    private func changeUnit(_ new: PortionUnit) {
        let g = grams
        unit = new
        let converted = Portion.convert(grams: g, to: new, servingGrams: food.servingGrams)
        amountText = NumFmt.amount(new == .grams ? converted.rounded() : (converted * 10).rounded() / 10)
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
            e.grams = grams; e.amount = amount; e.unit = unit; e.servings = servings; e.prep = food.canSwitchPrep ? prep : .none; e.meal = meal
            try? context.save()
            FoodRepository.syncToHealth(e)
        } else {
            let item = FoodRepository.upsert(food, context: context)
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

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// A labelled number field: "Calories  [ 480 ] kcal".
struct NumberRow: View {
    let label: String
    @Binding var text: String
    var unit = ""
    var tint: Color = .primary
    @FocusState private var focused: Bool

    /// Idle: "2,500", like everywhere else. Editing: the plain digits. A stray grouping comma in an edit is dropped (parseNumber reads "," as a decimal point).
    private var shown: Binding<String> {
        Binding(get: { focused ? text : (parseNumber(text).map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? text) },
                set: { text = Locale.current.decimalSeparator == "." ? $0.replacingOccurrences(of: ",", with: "") : $0 })
    }

    var body: some View {
        HStack {
            Text(label).foregroundStyle(tint)
            Spacer()
            TextField("0", text: shown).focused($focused).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 110)
            if !unit.isEmpty { Text(unit).foregroundStyle(.secondary).frame(minWidth: 28, alignment: .leading) }
        }
    }
}

func parseNumber(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }

// MARK: Quick Add

/// Calories + P/C/F only. Leave calories blank and it's worked out from the macros (4/4/9).
struct QuickAddSheet: View {
    let meal: Meal
    let day: Date
    var countsAsAdded = false
    var editing: LogEntry?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Environment(AppRouter.self) private var router
    @State private var kcal: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var mealChoice: Meal
    @State private var saved = false

    init(meal: Meal, day: Date, countsAsAdded: Bool = false, editing: LogEntry? = nil) {
        self.meal = meal; self.day = day; self.countsAsAdded = countsAsAdded; self.editing = editing
        let q = editing?.quickAdd
        _kcal = State(initialValue: q.map { NumFmt.amount($0.kcal) } ?? "")
        _protein = State(initialValue: q.map { NumFmt.amount($0.protein) } ?? "")
        _carbs = State(initialValue: q.map { NumFmt.amount($0.carbs) } ?? "")
        _fat = State(initialValue: q.map { NumFmt.amount($0.fat) } ?? "")
        _mealChoice = State(initialValue: editing?.meal ?? meal)
    }

    private var p: Double { parseNumber(protein) ?? 0 }
    private var c: Double { parseNumber(carbs) ?? 0 }
    private var f: Double { parseNumber(fat) ?? 0 }
    private var derivedKcal: Double { p * 4 + c * 4 + f * 9 }
    private var effectiveKcal: Double { parseNumber(kcal) ?? derivedKcal }
    private var valid: Bool { effectiveKcal > 0 }

    var body: some View {
        StackIfNeeded {
            Form {
                Section {
                    NumberRow(label: "Calories", text: $kcal, unit: "kcal", tint: .calories)
                    NumberRow(label: "Protein", text: $protein, unit: "g", tint: .protein)
                    NumberRow(label: "Carbs", text: $carbs, unit: "g", tint: .carbs)
                    NumberRow(label: "Fat", text: $fat, unit: "g", tint: .fat)
                } footer: {
                    if parseNumber(kcal) == nil, derivedKcal > 0 { Text("Calories will be \(NumFmt.int(derivedKcal)) from the macros.") }
                }
                Section { Picker("Meal", selection: $mealChoice) { ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) } } }
            }
            .keyboardDone()
            .navigationTitle(editing == nil ? "Quick Add" : "Edit Quick Add").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.tint(.primary) } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", systemImage: "checkmark") { save() }.disabled(!valid) }
                if let e = editing {
                    ToolbarItem(placement: .bottomBar) { Button("Remove from Log", role: .destructive) { FoodRepository.removeFromHealth(e); context.delete(e); try? context.save(); dismiss() } }
                }
            }
            .sensoryFeedback(.success, trigger: saved)
        }
        .shortSheet()
    }

    private func save() {
        let n = Nutrition(kcal: effectiveKcal, protein: p, carbs: c, fat: f)
        if let e = editing { e.quickAdd = n; e.meal = mealChoice; try? context.save(); FoodRepository.syncToHealth(e) }
        else {
            FoodRepository.quickAdd(n, meal: mealChoice, day: day, context: context)
            if countsAsAdded { router.addedCount += 1 }
        }
        saved.toggle(); dismiss()
    }
}

// MARK: Custom food

/// Starting values for the custom-food form (from a scanned label, or a barcode that wasn't found).
struct CustomFoodPrefill {
    var name = ""
    var brand = ""
    var barcode = ""
    var servingGrams: Double?
    var servingText: String?
    /// The label's numbers (per serving, or per 100 g when `per100g`).
    var perServing: Nutrition?
    var per100g = false
    /// Shown at the top of the form (what was read, and what to check).
    var note: String?
    /// A restaurant menu item: the brand is the restaurant, nutrition is per item, and the weight is optional.
    var restaurantItem = false
}

struct CustomFoodForm: View {
    let prefill: CustomFoodPrefill?
    let meal: Meal
    let day: Date
    var onSaved: (() -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.embeddedInStack) private var embedded
    @Environment(AppRouter.self) private var router
    @State private var name: String
    @State private var brand: String
    @State private var barcode: String
    @State private var perServingBasis: Bool
    @State private var servingGrams: String
    @State private var servingLabel: String
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fiber = ""
    @State private var sugar = ""
    @State private var sodium = ""
    @State private var satFat = ""
    @State private var chol = ""
    /// Every other nutrient, as typed (keyed by `Nutrient.rawValue`). Blank = not listed.
    @State private var more: [String: String] = [:]
    @State private var showMore = false
    @State private var state = FoodState.none
    @State private var yieldPct = ""
    @State private var favorite = false
    @State private var saved = false

    init(prefill: CustomFoodPrefill?, meal: Meal, day: Date, onSaved: (() -> Void)? = nil) {
        self.prefill = prefill; self.meal = meal; self.day = day; self.onSaved = onSaved
        _name = State(initialValue: prefill?.name ?? "")
        _brand = State(initialValue: prefill?.brand ?? "")
        _barcode = State(initialValue: prefill?.barcode ?? "")
        _perServingBasis = State(initialValue: (prefill?.perServing != nil && prefill?.per100g != true) || prefill?.restaurantItem == true)
        _servingGrams = State(initialValue: prefill?.servingGrams.map { NumFmt.amount($0) } ?? "")
        _servingLabel = State(initialValue: prefill?.servingText ?? "")
        if let n = prefill?.perServing {
            _kcal = State(initialValue: NumFmt.amount(n.kcal)); _protein = State(initialValue: NumFmt.amount(n.protein))
            _carbs = State(initialValue: NumFmt.amount(n.carbs)); _fat = State(initialValue: NumFmt.amount(n.fat))
            _fiber = State(initialValue: n.fiber > 0 ? NumFmt.amount(n.fiber) : ""); _sugar = State(initialValue: n.sugar > 0 ? NumFmt.amount(n.sugar) : "")
            _sodium = State(initialValue: n.sodiumMg > 0 ? NumFmt.amount(n.sodiumMg) : "")
            _satFat = State(initialValue: n.satFat > 0 ? NumFmt.amount(n.satFat) : ""); _chol = State(initialValue: n.cholesterolMg > 0 ? NumFmt.amount(n.cholesterolMg) : "")
        }
    }

    /// The board's nutrients the main section doesn't already ask for.
    static let moreNutrients: [Nutrient] = NutrientBoardGroup.allNutrients.filter { ![Nutrient.fiber, .sugar, .sodium].contains($0) }

    private var serving: Double? { parseNumber(servingGrams).flatMap { $0 > 0 ? $0 : nil } }
    private var entered: Nutrition {
        Nutrition(kcal: parseNumber(kcal) ?? 0, protein: parseNumber(protein) ?? 0, carbs: parseNumber(carbs) ?? 0, fat: parseNumber(fat) ?? 0,
                  fiber: parseNumber(fiber) ?? 0, sugar: parseNumber(sugar) ?? 0, sodiumMg: parseNumber(sodium) ?? 0,
                  satFat: parseNumber(satFat) ?? 0, cholesterolMg: parseNumber(chol) ?? 0)
    }
    /// Stored per 100 g. Per-serving entries need the serving weight to convert.
    private var per100g: Nutrition? {
        if perServingBasis { return serving.map { entered.scaled(by: 100 / $0) } ?? (isRestaurantItem ? entered : nil) }      // no weight: per item, on a nominal 100 g
        return entered
    }
    private var isRestaurantItem: Bool { prefill?.restaurantItem == true }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && entered.kcal > 0 && per100g != nil && (perServingBasis && !isRestaurantItem ? serving != nil : true) }

    var body: some View {
        StackIfNeeded {
            Form {
                if let note = prefill?.note {
                    Section { Label(note, systemImage: "text.viewfinder").font(.footnote).foregroundStyle(.secondary) }
                }
                if isRestaurantItem {
                    Section {
                        TextField("Item, e.g. Carnitas Burrito", text: $name)
                        TextField("Restaurant", text: $brand)
                        TextField("Counted as, e.g. 1 burrito", text: $servingLabel)
                        NumberRow(label: "Weight (optional)", text: $servingGrams, unit: "g")
                    } header: { Text("Menu Item") } footer: {
                        Text("Enter the nutrition for one item as the restaurant lists it. It is saved to My Foods.")
                    }
                } else {
                Section("Food") {
                    TextField("Name", text: $name)
                    TextField("Brand (optional)", text: $brand)
                    TextField("Barcode (optional)", text: $barcode).keyboardType(.numberPad)
                }
                Section {
                    Picker("Nutrition is per", selection: $perServingBasis) { Text("Serving").tag(true); Text("100 g").tag(false) }.pickerStyle(.segmented)
                    if perServingBasis {
                        NumberRow(label: "Serving size", text: $servingGrams, unit: "g")
                        TextField("Serving description, e.g. 1 bar", text: $servingLabel)
                    }
                } footer: {
                    if perServingBasis, serving == nil { Text("Enter the serving weight in grams so the food can be logged by weight.") }
                }
                }
                Section("Nutrition") {
                    NumberRow(label: "Calories", text: $kcal, unit: "kcal", tint: .calories)
                    NumberRow(label: "Protein", text: $protein, unit: "g", tint: .protein)
                    NumberRow(label: "Carbs", text: $carbs, unit: "g", tint: .carbs)
                    NumberRow(label: "Fat", text: $fat, unit: "g", tint: .fat)
                    NumberRow(label: "Fiber", text: $fiber, unit: "g")
                    NumberRow(label: "Sugar", text: $sugar, unit: "g")
                    NumberRow(label: "Sodium", text: $sodium, unit: "mg")
                    NumberRow(label: "Saturated fat", text: $satFat, unit: "g")
                    NumberRow(label: "Cholesterol", text: $chol, unit: "mg")
                }
                Section {
                    DisclosureGroup("More Nutrients", isExpanded: $showMore) {
                        ForEach(Self.moreNutrients) { n in
                            NumberRow(label: n.displayName, text: Binding(get: { more[n.rawValue] ?? "" }, set: { more[n.rawValue] = $0 }), unit: n.unit.rawValue)
                        }
                    }
                } footer: {
                    Text("Electrolytes, minerals, vitamins and caffeine, \(perServingBasis ? "per serving" : "per 100 g"). Leave a blank for anything the label doesn't list.")
                }
                if !isRestaurantItem { Section {
                    Picker("Weighed", selection: $state) { Text("Any").tag(FoodState.none); Text("Raw").tag(FoodState.raw); Text("Cooked").tag(FoodState.cooked) }
                    if state != .none {
                        NumberRow(label: "Cooked weight", text: $yieldPct, unit: "% of raw")
                    }
                } header: { Text("Raw or cooked") } footer: {
                    Text(state == .none ? "Tag meats as Raw so you can weigh them before cooking." : "Lets you log this food by raw or cooked weight. Chicken is about 75%, rice about 280%.")
                } }
                Section {
                    Toggle("Favorite", isOn: $favorite)
                    Button("Save and Add to \(meal.name)") { save(log: true) }.disabled(!valid)
                }
            }
            .keyboardDone()
            .navigationTitle(isRestaurantItem ? "New Menu Item" : "New Food").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !embedded { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.tint(.primary) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark") { save(log: false) }.disabled(!valid) }
            }
            .onChange(of: state) { _, s in
                if s != .none, yieldPct.isEmpty, let y = Cooking.defaultYield(for: name) { yieldPct = NumFmt.int(y * 100) }
            }
            .onChange(of: name) { _, n in if state == .none, Cooking.defaultsToRaw(n) { state = .raw } }
            .sensoryFeedback(.success, trigger: saved)
        }
    }

    private func save(log: Bool) {
        guard let per100 = per100g else { return }
        let sg = perServingBasis ? (serving ?? 100) : 100
        var label = perServingBasis ? (servingLabel.isEmpty ? "\(NumFmt.amount(sg)) g" : servingLabel) : "100 g"
        if isRestaurantItem {
            // "1 burrito", with its weight when you gave one: "1 burrito (450 g)"
            let counted = servingLabel.trimmingCharacters(in: .whitespaces).isEmpty ? "1 item" : servingLabel.trimmingCharacters(in: .whitespaces)
            label = serving.map { "\(counted) (\(NumFmt.amount($0)) g)" } ?? counted
        }
        let f = FoodItem(name: name.trimmingCharacters(in: .whitespaces), source: .custom, per100g: per100, servingGrams: sg, servingLabel: label, state: isRestaurantItem ? .none : state)
        // what you typed counts as listed (a typed 0 is a real 0); blank fields stay "not listed"
        let k = perServingBasis ? 100 / sg : 1.0
        var typed: [(Nutrient, String)] = [(.fiber, fiber), (.sugar, sugar), (.sodium, sodium), (.saturatedFat, satFat), (.cholesterol, chol)]
        typed += Self.moreNutrients.map { ($0, more[$0.rawValue] ?? "") }
        for (n, text) in typed {
            if let v = parseNumber(text) { f.micros[n.rawValue] = v * k }
        }
        f.brand = brand
        f.barcode = barcode.isEmpty ? nil : barcode
        f.isFavorite = favorite
        if state != .none, let y = parseNumber(yieldPct), y > 0 { f.cookedYield = y / 100 }
        context.insert(f)
        try? context.save()
        if log {
            let portion = FoodRepository.defaultPortion(f)
            FoodRepository.log(food: f, grams: portion.grams(servingGrams: sg), servings: portion.unit == .servings ? portion.amount : nil,
                               prep: f.canSwitchPrep ? FoodRepository.defaultPrep(f) : .none, unit: portion.unit, amount: portion.amount,
                               meal: meal, day: day, context: context)
            router.addedCount += 1
        }
        saved.toggle(); onSaved?(); dismiss()
    }
}

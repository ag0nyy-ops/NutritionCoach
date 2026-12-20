import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Search the same food index as the iPhone (bundled foods, your library, USDA and Open Food Facts) and log a portion.
struct MacAddFoodView: View {
    @Environment(\.modelContext) private var context
    @Environment(MacLogState.self) private var state
    @Query(sort: \FoodItem.lastUsed, order: .reverse) private var library: [FoodItem]
    @State private var query = ""
    @State private var results: [FoodCandidate] = []
    @State private var searching = false
    @State private var picked: FoodItem?

    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section("Recent") {
                    ForEach(library.filter { $0.lastUsed != nil }.prefix(30)) { f in
                        FoodRow(name: f.name, brand: f.brand, serving: f.servingLabel, perServing: f.per100g.forGrams(f.servingGrams))
                            .contentShape(Rectangle())
                            .onTapGesture { picked = f }
                    }
                }
            } else {
                Section {
                    if results.isEmpty && !searching { Text("No matches").foregroundStyle(.tertiary) }
                    ForEach(results) { c in
                        FoodRow(name: c.name, brand: c.brand, serving: c.servingLabel, perServing: c.perServing)
                            .contentShape(Rectangle())
                            .onTapGesture { picked = FoodRepository.upsert(c, context: context) }
                    }
                } header: {
                    HStack { Text("Results"); if searching { ProgressView().controlSize(.small) } }
                }
            }
        }
        .listStyle(.inset)
        .searchable(text: $query, placement: .toolbar, prompt: "Search foods or type a barcode")
        .navigationTitle("Add Food")
        .task(id: query) { await search() }
        .sheet(item: $picked) { f in PortionSheet(food: f) }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { results = []; return }
        try? await Task.sleep(for: .milliseconds(300))          // typing debounce; a new keystroke cancels this task
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        let lib = library.map(FoodRepository.candidate)
        let found = await FoodSearchHub.shared.foods(for: text, library: lib, limit: 25)
        guard !Task.isCancelled else { return }
        results = found
    }
}

struct FoodRow: View {
    let name: String, brand: String, serving: String
    let perServing: Nutrition
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text([brand, serving, Fmt.macros(perServing)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Fmt.int(perServing.kcal)) kcal").monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// How much, which meal, log it.
struct PortionSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(MacLogState.self) private var state
    let food: FoodItem
    @State private var amount: Double
    @State private var unit: PortionUnit
    @State private var meal: Meal = FoodRepository.defaultMeal()

    init(food: FoodItem) {
        self.food = food
        let p = FoodRepository.defaultPortion(food)
        _amount = State(initialValue: p.amount)
        _unit = State(initialValue: p.unit)
    }

    private var grams: Double { Portion(unit, amount).grams(servingGrams: food.servingGrams) }
    private var nutrition: Nutrition { food.per100g.forGrams(grams) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(food.name).font(.title2.weight(.semibold))
            if !food.brand.isEmpty { Text(food.brand).foregroundStyle(.secondary) }
            Form {
                HStack {
                    TextField("Amount", value: $amount, format: .number).frame(width: 90)
                    Picker("", selection: $unit) {
                        Text(food.servingLabel.isEmpty ? "servings" : "× \(food.servingLabel)").tag(PortionUnit.servings)
                        Text("g").tag(PortionUnit.grams)
                        Text("oz").tag(PortionUnit.ounces)
                    }
                    .labelsHidden()
                }
                Picker("Meal", selection: $meal) {
                    ForEach(Meal.allCases, id: \.self) { Text(MealNames.name($0)).tag($0) }
                }
            }
            HStack {
                Text("\(Fmt.int(nutrition.kcal)) kcal").font(.title3.weight(.semibold)).monospacedDigit()
                Text(Fmt.macros(nutrition)).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Log") { log() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(grams <= 0)
            }
        }
        .padding(22)
        .frame(width: 420)
        .onAppear { meal = state.meal }
    }

    private func log() {
        FoodRepository.log(food: food, grams: grams, servings: unit == .servings ? amount : nil, prep: food.canSwitchPrep ? FoodRepository.defaultPrep(food) : .none,
                           unit: unit, amount: amount, meal: meal, day: state.day, context: context)
        state.meal = meal
        dismiss()
    }
}

/// Calories and macros with no food behind them.
struct MacQuickAddView: View {
    @Environment(\.modelContext) private var context
    @Environment(MacLogState.self) private var state
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var meal: Meal = FoodRepository.defaultMeal()
    @State private var saved = false

    var body: some View {
        Form {
            Section {
                TextField("Calories", value: $kcal, format: .number)
                TextField("Protein (g)", value: $protein, format: .number)
                TextField("Carbs (g)", value: $carbs, format: .number)
                TextField("Fat (g)", value: $fat, format: .number)
                Picker("Meal", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text(MealNames.name($0)).tag($0) } }
            } footer: {
                Text("Logs to \(state.day.formatted(.dateTime.weekday(.wide).month().day())).")
            }
            HStack {
                Spacer()
                if saved { Label("Logged", systemImage: "checkmark").foregroundStyle(.secondary) }
                Button("Log") { log() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled((kcal ?? 0) <= 0)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 480)
        .navigationTitle("Quick Add")
        .onAppear { meal = state.meal }
    }

    private func log() {
        let n = Nutrition(kcal: kcal ?? 0, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0)
        FoodRepository.quickAdd(n, meal: meal, day: state.day, context: context)
        kcal = nil; protein = nil; carbs = nil; fat = nil
        saved = true
    }
}

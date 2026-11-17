import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Build a recipe from ingredients, weigh the finished dish, and log it by grams or servings.
struct RecipeEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    struct Ingredient: Identifiable { let id = UUID(); var food: FoodCandidate; var grams: Double }

    @State private var name = ""
    @State private var ingredients: [Ingredient] = []
    @State private var cooked = ""
    @State private var servings = "1"
    @State private var showPicker = false
    @State private var pending: FoodCandidate?
    @State private var editing: Ingredient?
    @State private var gramsText = ""
    @State private var saved = false

    #if DEBUG
    init() {
        guard DebugLaunch.flag("recipeDemo") else { return }
        func f(_ n: String, _ k: Double, _ p: Double, _ c: Double, _ fat: Double) -> FoodCandidate { FoodCandidate(name: n, source: .usda, per100g: Nutrition(kcal: k, protein: p, carbs: c, fat: fat)) }
        _name = State(initialValue: "Chicken + Rice Prep")
        _ingredients = State(initialValue: [Ingredient(food: f("Chicken Breast, raw", 120, 22.5, 0, 2.6), grams: 1360), Ingredient(food: f("Jasmine Rice, dry", 360, 7, 80, 0.6), grams: 400),
                                          Ingredient(food: f("Olive Oil", 884, 0, 0, 100), grams: 15), Ingredient(food: f("Soy Sauce", 53, 8, 5, 0), grams: 30), Ingredient(food: f("Garlic + Seasoning", 300, 10, 60, 2), grams: 10)])
        _cooked = State(initialValue: "2350"); _servings = State(initialValue: "5")
    }
    #endif

    private var rawTotal: Double { ingredients.reduce(0) { $0 + $1.grams } }
    private var cookedGrams: Double { parseNumber(cooked).flatMap { $0 > 0 ? $0 : nil } ?? rawTotal }
    private var servingCount: Double { max(1, parseNumber(servings) ?? 1) }
    private var total: Nutrition { RecipeMath.total(ingredients.map { ($0.food.per100g, $0.grams) }) }
    private var per100: Nutrition { RecipeMath.per100g(total: total, cookedGrams: cookedGrams) }
    private var servingGrams: Double { RecipeMath.servingGrams(cookedGrams: cookedGrams, servings: servingCount) }
    private var perServing: Nutrition { per100.forGrams(servingGrams) }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !ingredients.isEmpty && cookedGrams > 0 }

    var body: some View {
        NavigationStack {
            List {
                Section("Name") { TextField("Recipe name", text: $name).font(.title3.weight(.semibold)) }
                ingredientsSection
                yieldSection
                servingSection
            }
            .navigationTitle("New Recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.tint(.primary) }
                ToolbarItem(placement: .confirmationAction) { Button("Save recipe", systemImage: "checkmark") { save() }.disabled(!valid).tint(.green) }
            }
            .sheet(isPresented: $showPicker) {
                IngredientPicker { food in pending = food; gramsText = ""; showPicker = false }
            }
            .alert("Ingredient weight", isPresented: pendingBinding) { pendingAlert } message: { Text("Grams of \(pending?.name ?? "this ingredient"), as weighed before cooking.") }
            .alert("Ingredient weight", isPresented: editingBinding) { editingAlert }
            .sensoryFeedback(.success, trigger: saved)
        }
    }

    private var pendingBinding: Binding<Bool> { Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }) }
    private var editingBinding: Binding<Bool> { Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }) }

    @ViewBuilder private var pendingAlert: some View {
        TextField("grams", text: $gramsText).keyboardType(.decimalPad)
        Button("Add") {
            if let f = pending, let g = parseNumber(gramsText), g > 0 { ingredients.append(Ingredient(food: f, grams: g)) }
            pending = nil
        }
        Button("Cancel", role: .cancel) { pending = nil }
    }

    @ViewBuilder private var editingAlert: some View {
        TextField("grams", text: $gramsText).keyboardType(.decimalPad)
        Button("Save") {
            if let e = editing, let g = parseNumber(gramsText), g > 0, let i = ingredients.firstIndex(where: { $0.id == e.id }) { ingredients[i].grams = g }
            editing = nil
        }
        Button("Cancel", role: .cancel) { editing = nil }
    }

    private var ingredientsSection: some View {
        Section {
            ForEach(ingredients) { i in ingredientRow(i) }
            Button { showPicker = true } label: {
                Label("Add Ingredient", systemImage: "plus.circle.fill").font(.body.weight(.semibold)).foregroundStyle(.green)
            }
        } header: {
            HStack { Text("Ingredients"); Spacer(); Text("weighed raw").textCase(nil) }
        }
    }

    private func ingredientRow(_ i: Ingredient) -> some View {
        let kcal = NumFmt.grouped(i.food.per100g.forGrams(i.grams).kcal)
        return Button { editing = i; gramsText = NumFmt.amount(i.grams) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(i.food.name).lineLimit(1)
                    Text("\(NumFmt.grouped(i.grams)) g").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text(kcal).font(.system(.body, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { ingredients.removeAll { $0.id == i.id } } }
    }

    private var yieldSection: some View {
        Section {
            NumberRow(label: "Cooked weight", text: $cooked, unit: "g")
            NumberRow(label: "Servings", text: $servings)
        } header: { Text("Yield") } footer: {
            if parseNumber(cooked) == nil, !ingredients.isEmpty {
                Text("Weigh the finished dish. Blank uses the ingredients' total (\(NumFmt.grouped(rawTotal)) g), which is only right if nothing cooks off.")
            }
        }
    }

    private var servingSection: some View {
        let ps = perServing
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("PER SERVING · \(NumFmt.int(servingGrams)) G").font(.footnote.weight(.bold)).foregroundStyle(.secondary).tracking(0.4)
                    Spacer()
                    Text("\(NumFmt.int(per100.kcal)) kcal / 100 g").font(.caption).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 6) {
                    stat(NumFmt.int(ps.kcal), "kcal", .calories)
                    stat(NumFmt.g(ps.protein), "protein", .protein)
                    stat(NumFmt.g(ps.carbs), "carbs", .carbs)
                    stat(NumFmt.g(ps.fat), "fat", .fat)
                }
                Text("Log by grams of the finished dish or by servings.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(.title2, weight: .semibold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        let snapshots = ingredients.map { i -> RecipeIngredient in
            let item = FoodRepository.upsert(i.food, context: context)
            return RecipeIngredient(foodID: item.id, name: i.food.name, grams: i.grams, total: i.food.per100g.forGrams(i.grams))
        }
        let r = Recipe(name: name.trimmingCharacters(in: .whitespaces), ingredients: snapshots, cookedGrams: cookedGrams, servings: servingCount)
        context.insert(r)
        FoodRepository.saveRecipe(r, context: context)
        saved.toggle(); dismiss()
    }
}

/// Search-or-pick a food to use as an ingredient.
private struct IngredientPicker: View {
    let onPick: (FoodCandidate) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \FoodItem.name) private var library: [FoodItem]
    @State private var model = FoodSearchModel()

    var body: some View {
        NavigationStack {
            let local = library.map(FoodRepository.candidate)
            // ingredients are weighed, so a menu item that has no weight cannot be one
            let items = (model.query.count >= 2 ? model.results(local: local) : FoodSearch.recents(local) + local.filter { $0.useCount == 0 && !$0.isFavorite }).filter { !$0.isWeightless }
            List {
                if !model.errors.isEmpty { Label(FoodRowText.friendly(model.errors), systemImage: "wifi.slash").font(.footnote).foregroundStyle(.secondary) }
                ForEach(items) { c in
                    Button { onPick(c) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).lineLimit(1)
                            Text("\(c.source.label) · \(NumFmt.int(c.per100g.kcal)) kcal / 100 g · \(NumFmt.int(c.per100g.protein))g protein").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }.foregroundStyle(.primary)
                }
                if items.isEmpty { Text(model.loading ? "Searching…" : "Search for an ingredient.").foregroundStyle(.secondary) }
            }
            .searchable(text: $model.query, prompt: "Chicken breast, rice, olive oil")
            .task(id: model.query) { await model.fetch(library: library.map(FoodRepository.candidate)) }
            .navigationTitle("Add Ingredient").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.tint(.primary) } }
        }
    }
}

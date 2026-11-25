import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic

/// Adding something new: type it (matched against the food database as you type), scan a barcode, or scan a label.
/// Every result shows what it would leave of today's calories before you log it.
extension MacroBudgetPage {
    var searching: Bool { !search.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var addCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add something else").font(.headline)
            mealPicker
            searchField
            if searching {
                searchResults
            } else {
                scanButtons
            }
        }
        .foodCard(padding: 16)
    }

    @ViewBuilder private var mealPicker: some View {
        if typeSize.isAccessibilitySize {
            Picker("Logging to", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) } }
                .pickerStyle(.menu)
        } else {
            HStack(spacing: 6) {
                ForEach(Meal.allCases, id: \.self) { m in
                    Button { meal = m; actions.touch() } label: {
                        Text(m.name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(meal == m ? Color.white : .primary)
                            .background(meal == m ? Color.actionGreen : Color(.tertiarySystemFill), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(meal == m ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Logging to")
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Type a food, like 2 eggs", text: $search.query)
                .focused($searchFocused)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityIdentifier("mb4.search")
            if searching {
                Button { search.query = ""; searchFocused = false } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 44)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
    }

    private var scanButtons: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                addButton("Scan barcode", "barcode.viewfinder") { actions.scan(.barcode) }
                addButton("Scan label", "text.viewfinder") { actions.scan(.label) }
            }
            HStack(spacing: 8) {
                addButton("Quick calories", "bolt") { let d = actions.prepareToLog(); actions.open(.quick(meal, d)) }
                addButton("More ways", "ellipsis") { actions.moreWays() }
            }
        }
    }

    private func addButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered).tint(.primary)
    }

    // MARK: results

    @ViewBuilder private var searchResults: some View {
        let items = Array(search.foods.prefix(8))
        VStack(alignment: .leading, spacing: 0) {
            if search.offline {
                Label(FoodRowText.friendly(search.errors), systemImage: "wifi.slash").font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
            }
            if let hit = search.barcodeHit { resultRow(hit); Divider() }
            if items.isEmpty, search.barcodeHit == nil {
                if search.loading {
                    HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }.padding(.vertical, 8)
                } else {
                    Text("No match for “\(search.query)”.").foregroundStyle(.secondary).padding(.vertical, 6)
                    Button("Create “\(search.query)”", systemImage: "plus") { let d = actions.prepareToLog(); actions.open(.newFood(meal, d)) }
                }
            } else {
                ForEach(items) { c in
                    resultRow(c)
                    if c.id != items.last?.id { Divider() }
                }
                if search.loading { HStack { ProgressView(); Text("Searching online…").font(.footnote).foregroundStyle(.secondary) }.padding(.top, 8) }
            }
        }
    }

    private func resultRow(_ c: FoodCandidate) -> some View {
        let lib = c.localID.flatMap { id in library.first { $0.id == id } }
        let last = lib.flatMap { $0.lastAmount > 0 ? Portion($0.lastUnit, $0.lastAmount) : nil }
        let applied = search.applied(c)
        let grams = applied?.grams ?? (last ?? c.defaultPortion).grams(servingGrams: c.servingGrams)
        let n = c.per100g.forGrams(grams)
        let isLogged = logged["c:\(c.dedupeKey)"] != nil
        return HStack(spacing: 10) {
            Button { openDetail(c) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).oneLineUnlessLargeText()
                    Text(FoodRowText.subtitle(c, portion: last, applied: applied)).font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    Text(resultCost(n, logged: isLogged)).font(.footnote.weight(.medium)).monospacedDigit()
                        .foregroundStyle(isLogged ? Color.actionGreen : (budget.hasTarget && n.kcal > budget.calories.left ? Color.caloriesOver : .secondary))
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { withAnimation(.snappy) { log(c) } } label: {
                Image(systemName: isLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.title).symbolRenderingMode(.palette).foregroundStyle(.white, Color.actionGreen)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isLogged ? "Take \(c.name) back off" : "Log \(c.name)")
        }
        .padding(.vertical, 8)
    }

    private func resultCost(_ n: Nutrition, logged: Bool) -> String {
        if logged { return "Logged to \(meal.name). Tap the check to undo." }
        let base = "\(NumFmt.grouped(n.kcal)) kcal · \(NumFmt.macros(n))"
        return budget.hasTarget ? "\(base) · \(MB4Text.leaves(budget.calories.left - n.kcal))" : base
    }
}

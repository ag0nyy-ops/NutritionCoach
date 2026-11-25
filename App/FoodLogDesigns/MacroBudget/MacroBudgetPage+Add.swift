import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic
import HealthDesign

/// Adding something new: type it (matched against the food database as you type), scan a barcode, or scan a label.
/// Every result shows what it would leave of today's calories before you log it.
extension MacroBudgetPage {
    var searching: Bool { !search.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var addCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Add something else").font(Theme.Typography.cardTitle)
            mealPicker
            searchField
            if searching {
                searchResults
            } else {
                scanButtons
            }
        }
        .healthCard()
    }

    @ViewBuilder private var mealPicker: some View {
        if typeSize.isAccessibilitySize {
            Picker("Logging to", selection: $meal) { ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) } }
                .pickerStyle(.menu)
        } else {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(Meal.allCases, id: \.self) { m in
                    Button { withAnimation(Theme.Motion.snappy) { meal = m }; actions.touch() } label: {
                        Text(m.name).font(Theme.Typography.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(meal == m ? Color.white : Color.primary)
                            .background(meal == m ? accent.color : Theme.Surface.fill, in: Capsule())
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
        HStack(spacing: Theme.Spacing.xs) {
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
        .padding(.horizontal, Theme.Spacing.sm).frame(minHeight: Theme.Spacing.rowMinHeight)
        .background(Theme.Surface.fill, in: Theme.Shapes.control)
    }

    private var scanButtons: some View {
        VStack(spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                addButton("Scan barcode", "barcode.viewfinder") { actions.scan(.barcode) }
                addButton("Scan label", "text.viewfinder") { actions.scan(.label) }
            }
            HStack(spacing: Theme.Spacing.xs) {
                addButton("Quick calories", "bolt.fill") { let d = actions.prepareToLog(); actions.open(.quick(meal, d)) }
                addButton("More ways", "ellipsis") { actions.moreWays() }
            }
        }
    }

    private func addButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).foregroundStyle(.primary)
            } icon: {
                Image(systemName: symbol).foregroundStyle(accent.color)
            }
            .font(Theme.Typography.detail.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight)
            .padding(.horizontal, Theme.Spacing.xs)
            .background(Theme.Surface.fill, in: Theme.Shapes.tile)
            .contentShape(Theme.Shapes.tile)
        }
        .buttonStyle(.plain)
    }

    // MARK: results

    @ViewBuilder private var searchResults: some View {
        let items = Array(search.foods.prefix(8))
        VStack(alignment: .leading, spacing: 0) {
            if search.offline {
                Label(FoodRowText.friendly(search.errors), systemImage: "wifi.slash").font(Theme.Typography.footnote).foregroundStyle(.secondary).padding(.bottom, Theme.Spacing.xs)
            }
            if let hit = search.barcodeHit { resultRow(hit); Divider() }
            if items.isEmpty, search.barcodeHit == nil {
                if search.loading {
                    HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }.padding(.vertical, Theme.Spacing.xs)
                } else {
                    Text("No match for “\(search.query)”.").foregroundStyle(.secondary).padding(.vertical, Theme.Spacing.xs)
                    Button("Create “\(search.query)”", systemImage: "plus") { let d = actions.prepareToLog(); actions.open(.newFood(meal, d)) }
                }
            } else {
                ForEach(items) { c in
                    resultRow(c)
                    if c.id != items.last?.id { Divider() }
                }
                if search.loading { HStack { ProgressView(); Text("Searching online…").font(Theme.Typography.footnote).foregroundStyle(.secondary) }.padding(.top, Theme.Spacing.xs) }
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
        return HStack(spacing: Theme.Spacing.sm) {
            Button { openDetail(c) } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    Text(c.name).font(Theme.Typography.rowLabel).oneLineUnlessLargeText()
                    Text(FoodRowText.subtitle(c, portion: last, applied: applied)).font(Theme.Typography.footnote).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    Text(resultCost(n, logged: isLogged)).font(Theme.Typography.footnote.weight(.medium)).monospacedDigit()
                        .foregroundStyle(isLogged ? accent.color : (budget.hasTarget && n.kcal > budget.calories.left ? Theme.Palette.caloriesOver : Color.secondary))
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { withAnimation(Theme.Motion.snappy) { log(c) } } label: {
                Image(systemName: isLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.title).symbolRenderingMode(.palette).foregroundStyle(.white, accent.color)
                    .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight).contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isLogged ? "Take \(c.name) back off" : "Log \(c.name)")
        }
        .padding(.vertical, Theme.Spacing.xs)
    }

    private func resultCost(_ n: Nutrition, logged: Bool) -> String {
        if logged { return "Logged to \(meal.name). Tap the check to undo." }
        let base = "\(NumFmt.grouped(n.kcal)) kcal · \(NumFmt.macros(n))"
        return budget.hasTarget ? "\(base) · \(MB4Text.leaves(budget.calories.left - n.kcal))" : base
    }
}

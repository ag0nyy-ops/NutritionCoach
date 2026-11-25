import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic
import HealthDesign

/// The add card: which meal it goes to, one search field, and under it either what fits the budget (one tap to log) or what you typed.
/// Scanning and the other ways to add sit at its foot. Every food shows what it would leave before you log it.
extension FoodLogPage {
    struct FitsRow: Identifiable {
        let food: FoodItem
        /// nil for a food just logged from here that no longer fits (kept so its check can take it back off)
        let suggestion: BudgetSuggestion?
        var id: UUID { food.id }
    }

    var searching: Bool { !search.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var fitsRows: [FitsRow] {
        let used = library.filter { $0.useCount > 0 }
        let byID = Dictionary(used.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let candidates = used.map { BudgetCandidate(id: $0.id, name: $0.name, portion: FoodLogText.relogNutrition($0), useCount: $0.useCount, lastUsed: $0.lastUsed) }
        var rows = BudgetSuggestions.rank(candidates, budget: budget, limit: 8).compactMap { s in byID[s.id].map { FitsRow(food: $0, suggestion: s) } }
        // what you logged from this list stays on it, with its check, until you leave
        let listed = Set(rows.map(\.id))
        let justLogged = used.filter { isLogged("food:\($0.id.uuidString)") && !listed.contains($0.id) }
        rows.insert(contentsOf: justLogged.map { FitsRow(food: $0, suggestion: nil) }, at: 0)
        return rows
    }

    var fitsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(searching ? "Add a food" : (budget.hasTarget ? "Fits your budget" : "Your usual foods"))
                .font(Theme.Typography.cardTitle)
                .accessibilityAddTraits(.isHeader)
            mealPicker
            searchField
            if searching {
                searchResults
            } else {
                fitsList
                addButtons
            }
        }
        .healthCard()
        .animation(Theme.Motion.snappy, value: searching)
        .accessibilityIdentifier("foodlog.fitsCard")
    }

    // MARK: meal and search

    @ViewBuilder private var mealPicker: some View {
        let chosen = meal
        if typeSize.isAccessibilitySize {
            Picker("Adding to", selection: Binding(get: { chosen }, set: { mealOverride = $0; actions.touch() })) {
                ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
        } else {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(Meal.allCases, id: \.self) { m in
                    Button { withAnimation(Theme.Motion.snappy) { mealOverride = m }; actions.touch() } label: {
                        Text(m.name).font(Theme.Typography.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight)
                            .foregroundStyle(chosen == m ? Color.white : Color.primary)
                            .background(chosen == m ? accent.color : Theme.Surface.fill, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Add to \(m.name)")
                    .accessibilityAddTraits(chosen == m ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var searchField: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search or type \"2 eggs\"", text: $search.query)
                .focused($searchFocused)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit { if let top = searchHits.first { withAnimation(Theme.Motion.snappy) { log(top) } } }
                .accessibilityIdentifier("foodlog.search")
            if searching {
                Button { search.query = ""; searchFocused = false } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight).contentShape(Rectangle())
                }
                .buttonStyle(.borderless).accessibilityLabel("Clear")
            }
        }
        .padding(.leading, Theme.Spacing.sm)
        .frame(minHeight: Theme.Spacing.rowMinHeight + Theme.Spacing.xxs)
        .background(Theme.Surface.fill, in: Theme.Shapes.control)
    }

    // MARK: fits your budget

    @ViewBuilder private var fitsList: some View {
        let rows = fitsRows
        let visible = showAllFits ? rows : Array(rows.prefix(4))
        if rows.isEmpty {
            Text(emptyFitsText).font(Theme.Typography.detail).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, Theme.Spacing.xxs)
        } else {
            VStack(spacing: 0) {
                ForEach(visible) { row in
                    fitsRow(row)
                    if row.id != visible.last?.id { Divider() }
                }
                if rows.count > 4 {
                    Button(showAllFits ? "Show fewer" : "Show \(rows.count - 4) more") {
                        withAnimation(Theme.Motion.snappy) { showAllFits.toggle() }
                        actions.touch()
                    }
                    .font(Theme.Typography.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight)
                }
            }
            .accessibilityIdentifier("foodlog.fits")
        }
    }

    private var emptyFitsText: String {
        if library.contains(where: { $0.useCount > 0 }) {
            return budget.calories.left <= 0 ? "You've used today's budget, so anything else goes over." : "Nothing you usually eat fits what's left. Search above."
        }
        return "Foods you log show up here, ready to log again in one tap when they fit."
    }

    private func fitsRow(_ row: FitsRow) -> some View {
        let f = row.food
        let key = "food:\(f.id.uuidString)"
        let done = isLogged(key)
        let n = FoodLogText.relogNutrition(f)
        let portion = FoodRowText.subtitle(FoodRepository.candidate(f), portion: FoodRepository.defaultPortion(f))
        return HStack(spacing: Theme.Spacing.sm) {
            Button { openDetail(f) } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(f.name).font(Theme.Typography.rowLabel.weight(.medium)).oneLineUnlessLargeText()
                        if let why = row.suggestion?.why, let tag = whyTag(why) { FoodLogTag(text: tag.text, color: tag.color) }
                    }
                    Text(portion).font(Theme.Typography.footnote).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    Text(done ? "Logged to \(meal.name). Tap the check to take it off." : costLine(n))
                        .font(Theme.Typography.footnote.weight(.medium)).monospacedDigit()
                        .foregroundStyle(done ? accent.color : Color.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight + Theme.Spacing.sm, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it to change the amount")
            FoodLogPlusButton(done: done, name: f.name) { withAnimation(Theme.Motion.snappy) { relog(f) } }
        }
        .padding(.vertical, Theme.Spacing.xxs)
    }

    /// "320 kcal · 32 P · leaves 880"
    private func costLine(_ n: Nutrition) -> String {
        var parts = ["\(NumFmt.grouped(n.kcal)) kcal", "\(NumFmt.int(n.protein)) P"]
        if budget.hasTarget { parts.append(FoodLogText.leaves(budget.calories.left - n.kcal)) }
        return parts.joined(separator: " · ")
    }

    private func whyTag(_ why: BudgetSuggestion.Why) -> (text: String, color: Color)? {
        switch why {
        case .protein: (text: "Protein", color: Theme.Palette.protein)
        case .usual: (text: "Usual", color: Color.secondary)
        case .light: (text: "Light", color: Theme.Palette.calories)
        case .fits: nil
        }
    }

    // MARK: other ways to add

    private var addButtons: some View {
        Grid(horizontalSpacing: Theme.Spacing.xs, verticalSpacing: Theme.Spacing.xs) {
            GridRow {
                addButton("Scan barcode", "barcode.viewfinder") { actions.scan(.barcode, meal) }
                addButton("Scan label", "text.viewfinder") { actions.scan(.label, meal) }
            }
            GridRow {
                addButton("Quick calories", "bolt.fill") { let d = actions.prepareToLog(); actions.open(.quick(logMeal(for: d), d)) }
                addButton("More ways", "ellipsis.circle") { actions.moreWays() }
            }
        }
        .padding(.top, Theme.Spacing.xxs)
    }

    private func addButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title).foregroundStyle(.primary)
            } icon: {
                Image(systemName: symbol).foregroundStyle(accent.color)
            }
            .font(Theme.Typography.detail.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight + Theme.Spacing.xs)
            .padding(.horizontal, Theme.Spacing.xs)
            .background(Theme.Surface.fill, in: Theme.Shapes.tile)
            .contentShape(Theme.Shapes.tile)
        }
        .buttonStyle(.borderless)
    }

    // MARK: search results

    /// The barcode hit (a typed or pasted code) first, then the ranked foods; eight at most.
    var searchHits: [FoodCandidate] {
        var seen = Set<String>()
        return ([search.barcodeHit].compactMap { $0 } + search.foods).filter { seen.insert($0.id).inserted }.prefix(8).map { $0 }
    }

    @ViewBuilder private var searchResults: some View {
        let hits = searchHits
        VStack(alignment: .leading, spacing: 0) {
            if search.offline {
                Label(FoodRowText.friendly(search.errors), systemImage: "wifi.slash")
                    .font(Theme.Typography.footnote).foregroundStyle(.secondary).padding(.bottom, Theme.Spacing.xs)
            }
            if hits.isEmpty {
                if search.loading {
                    HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }.padding(.vertical, Theme.Spacing.xs)
                } else {
                    Text("No match for “\(search.query)”.").foregroundStyle(.secondary).padding(.vertical, Theme.Spacing.xs)
                    Button("Create “\(search.query)”", systemImage: "plus") {
                        let d = actions.prepareToLog(); actions.open(.newFood(logMeal(for: d), d))
                    }
                    .buttonStyle(.borderless)
                    .frame(minHeight: Theme.Spacing.rowMinHeight)
                }
            } else {
                ForEach(hits) { c in
                    resultRow(c)
                    if c.id != hits.last?.id { Divider() }
                }
                if search.loading {
                    HStack { ProgressView(); Text("Searching online…").font(Theme.Typography.footnote).foregroundStyle(.secondary) }
                        .padding(.top, Theme.Spacing.xs)
                }
            }
        }
    }

    private func resultRow(_ c: FoodCandidate) -> some View {
        let lib = c.localID.flatMap { id in library.first { $0.id == id } }
        let last = lib.flatMap { $0.lastAmount > 0 ? Portion($0.lastUnit, $0.lastAmount) : nil }
        let applied = search.applied(c)
        let grams = applied?.grams ?? (last ?? c.defaultPortion).grams(servingGrams: c.servingGrams)
        let n = c.per100g.forGrams(grams)
        let done = isLogged("c:\(c.dedupeKey)")
        let over = budget.hasTarget && n.kcal > budget.calories.left
        return HStack(spacing: Theme.Spacing.sm) {
            Button { openDetail(c) } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    Text(c.name).font(Theme.Typography.rowLabel).oneLineUnlessLargeText()
                    Text(FoodRowText.subtitle(c, portion: last, applied: applied)).font(Theme.Typography.footnote).foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    Text(resultCost(n)).font(Theme.Typography.footnote.weight(.medium)).monospacedDigit()
                        .foregroundStyle(over ? Theme.Palette.caloriesOver : Color.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight + Theme.Spacing.sm, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it to change the amount")
            FoodLogPlusButton(done: done, name: c.name) { withAnimation(Theme.Motion.snappy) { log(c) } }
        }
        .padding(.vertical, Theme.Spacing.xxs)
    }

    private func resultCost(_ n: Nutrition) -> String {
        let base = "\(NumFmt.grouped(n.kcal)) kcal · \(NumFmt.macros(n))"
        return budget.hasTarget ? "\(base) · \(FoodLogText.leaves(budget.calories.left - n.kcal))" : base
    }
}

/// The big round + that logs a food in one tap; a check once it's logged, and a second tap takes it back off.
struct FoodLogPlusButton: View {
    let done: Bool
    let name: String
    let action: () -> Void
    @Environment(\.healthAccent) private var accent

    var body: some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : "plus.circle.fill")
                .font(.system(size: 34))
                .symbolRenderingMode(.palette).foregroundStyle(.white, accent.color)
                .frame(width: Theme.Spacing.rowMinHeight + Theme.Spacing.xs, height: Theme.Spacing.rowMinHeight + Theme.Spacing.xs)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(done ? "Take \(name) back off" : "Log \(name)")
        .accessibilityAddTraits(done ? .isSelected : [])
    }
}

/// A small capsule label: why a food is suggested.
struct FoodLogTag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(Theme.Typography.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, Theme.Spacing.xs).padding(.vertical, Theme.Spacing.hairline)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// What a food costs against the budget, in words.
enum FoodLogText {
    /// "leaves 820" / "fills it" / "140 over", in calories.
    static func leaves(_ kcalLeftAfter: Double) -> String {
        let v = kcalLeftAfter.rounded()
        if v > 0 { return "leaves \(NumFmt.grouped(v))" }
        if v == 0 { return "fills it" }
        return "\(NumFmt.grouped(-v)) over"
    }

    /// The nutrition a one-tap re-log of this food adds: last time's amount and raw/cooked, else one serving.
    @MainActor static func relogNutrition(_ f: FoodItem) -> Nutrition {
        let p = FoodRepository.defaultPortion(f)
        let prep = f.lastAmount > 0 && f.lastPrep != .none ? f.lastPrep : FoodRepository.defaultPrep(f)
        return f.per100g(as: f.canSwitchPrep ? prep : .none).forGrams(p.grams(servingGrams: f.servingGrams))
    }
}

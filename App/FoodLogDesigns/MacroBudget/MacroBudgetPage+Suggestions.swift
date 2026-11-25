import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic

/// "Fits your budget": foods you log often that still fit what's left, ranked by MacroBudgetLogic.
extension MacroBudgetPage {
    struct SuggestionRow: Identifiable {
        let food: FoodItem
        let suggestion: BudgetSuggestion?          // nil for a food you just logged from here that no longer fits (kept so the tap can undo)
        var id: UUID { food.id }
    }

    var suggestionRows: [SuggestionRow] {
        let used = library.filter { $0.useCount > 0 }
        let byID = Dictionary(used.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let candidates = used.map { BudgetCandidate(id: $0.id, name: $0.name, portion: MB4Text.relogNutrition($0), useCount: $0.useCount, lastUsed: $0.lastUsed) }
        var rows = BudgetSuggestions.rank(candidates, budget: budget).compactMap { s in byID[s.id].map { SuggestionRow(food: $0, suggestion: s) } }
        // what you logged from this list stays on it (with its check) until you leave, even once it no longer fits
        let shown = Set(rows.map(\.id))
        let justLogged = used.filter { logged["food:\($0.id.uuidString)"] != nil && !shown.contains($0.id) }
        rows.insert(contentsOf: justLogged.map { SuggestionRow(food: $0, suggestion: nil) }, at: 0)
        return rows
    }

    @ViewBuilder var suggestionsCard: some View {
        let rows = suggestionRows
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(budget.hasTarget ? "Fits your budget" : "Your usual foods").font(.headline)
                Spacer()
                Text("Logging to \(meal.name)").font(.footnote).foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                Text(emptySuggestionText).font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        suggestionRow(row)
                        if row.id != rows.last?.id { Divider().padding(.leading, 4) }
                    }
                }
            }
        }
        .foodCard(padding: 16)
        .accessibilityIdentifier("mb4.suggestions")
    }

    private var emptySuggestionText: String {
        if library.contains(where: { $0.useCount > 0 }) {
            return budget.calories.left <= 0 ? "You've used today's budget. Anything else goes over." : "Nothing you usually log fits what's left. Search below."
        }
        return "Foods you log show up here, ready to log again in one tap when they fit."
    }

    private func suggestionRow(_ row: SuggestionRow) -> some View {
        let f = row.food
        let isLogged = logged["food:\(f.id.uuidString)"] != nil
        let n = MB4Text.relogNutrition(f)
        let candidate = FoodRepository.candidate(f)
        let portion = FoodRowText.subtitle(candidate, portion: FoodRepository.defaultPortion(f))
        return HStack(spacing: 10) {
            Button { openDetail(f) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(f.name).font(.body.weight(.medium)).oneLineUnlessLargeText()
                        if let why = row.suggestion?.why, let tag = whyTag(why) {
                            Text(tag.text).font(.caption2.weight(.semibold)).foregroundStyle(tag.color)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(tag.color.opacity(0.14), in: .capsule)
                        }
                    }
                    Text(portion).font(.footnote).foregroundStyle(.secondary).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    Text(costLine(n, logged: isLogged)).font(.footnote.weight(.medium)).foregroundStyle(isLogged ? Color.actionGreen : .secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { withAnimation(.snappy) { relog(f) } } label: {
                Image(systemName: isLogged ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.title).symbolRenderingMode(.palette).foregroundStyle(.white, Color.actionGreen)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isLogged ? "Take \(f.name) back off" : "Log \(f.name)")
            .accessibilityAddTraits(isLogged ? .isSelected : [])
        }
        .padding(.vertical, 8)
    }

    /// "320 kcal · 32 P · leaves 880", or once logged, "Logged · tap ✓ to undo".
    private func costLine(_ n: Nutrition, logged: Bool) -> String {
        if logged { return "Logged to \(meal.name). Tap the check to undo." }
        var parts = ["\(NumFmt.grouped(n.kcal)) kcal", "\(NumFmt.int(n.protein)) P"]
        if budget.hasTarget { parts.append(MB4Text.leaves(budget.calories.left - n.kcal)) }
        return parts.joined(separator: " · ")
    }

    private func whyTag(_ why: BudgetSuggestion.Why) -> (text: String, color: Color)? {
        switch why {
        case .protein: (text: "Protein", color: Color.protein)
        case .usual: (text: "Usual", color: Color.secondary)
        case .light: (text: "Light", color: Color.calories)
        case .fits: nil
        }
    }
}

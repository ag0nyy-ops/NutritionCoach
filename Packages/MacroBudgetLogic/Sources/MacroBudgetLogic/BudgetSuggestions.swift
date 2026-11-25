import Foundation
import NutritionCore

/// A food you've logged before, at the portion a one-tap re-log would use.
public struct BudgetCandidate: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Nutrition of the portion the re-log uses (last amount, else one serving).
    public var portion: Nutrition
    public var useCount: Int
    public var lastUsed: Date?
    public init(id: UUID, name: String, portion: Nutrition, useCount: Int, lastUsed: Date?) {
        self.id = id; self.name = name; self.portion = portion; self.useCount = useCount; self.lastUsed = lastUsed
    }
}

/// A suggestion: the food, why it's offered, and what's left after it.
public struct BudgetSuggestion: Equatable, Sendable, Identifiable {
    public enum Why: Equatable, Sendable {
        /// Covers a real share of the protein still to go, without much else.
        case protein
        /// Something you log often.
        case usual
        /// Small enough to fit almost any time.
        case light
        /// Fits, nothing special.
        case fits
    }
    public var candidate: BudgetCandidate
    public var why: Why
    public var score: Double
    public var after: Nutrition
    public var id: UUID { candidate.id }
}

/// Ranks your recent and frequent foods by how well they fit what's left today.
public enum BudgetSuggestions {
    /// Calories a food may go over what's left and still count as fitting (a 260 kcal bar with 240 left still fits).
    public static let kcalSlack = 50.0
    /// Grams a food may go over the carbs or fat left. Protein over is never a reason to skip a food.
    public static let gramSlack = 8.0
    /// Protein still to go before protein-dense foods get the boost.
    public static let proteinGapForBoost = 20.0

    public static func rank(_ foods: [BudgetCandidate], budget: MacroBudget, now: Date = .now, limit: Int = 6) -> [BudgetSuggestion] {
        let left = budget.remaining
        let pool = foods.filter { $0.useCount > 0 && $0.portion.kcal > 0 }
        let maxUse = Double(pool.map(\.useCount).max() ?? 1)
        var seen = Set<String>()

        let scored: [BudgetSuggestion] = pool.compactMap { f in
            let n = f.portion
            if budget.hasTarget {
                guard n.kcal <= left.kcal + kcalSlack,
                      n.carbs <= left.carbs + gramSlack,
                      n.fat <= left.fat + gramSlack else { return nil }
            }
            // protein's share of the calories, 40 % counts as full marks
            let density = min(1, n.protein * 4 / n.kcal / 0.4)
            let gapClosed = left.protein > 0 ? min(1, n.protein / left.protein) : 0
            let proteinWanted = budget.hasTarget && left.protein >= proteinGapForBoost
            let freq = log(1 + Double(f.useCount)) / log(1 + maxUse)
            let days = f.lastUsed.map { max(0, now.timeIntervalSince($0) / 86_400) } ?? 30
            let recency = max(0, 1 - days / 14)

            let score = 0.35 * density * (proteinWanted ? 1 : 0.3) + 0.15 * gapClosed + 0.3 * freq + 0.2 * recency
            let why: BudgetSuggestion.Why =
                proteinWanted && density >= 0.75 && gapClosed >= 0.15 ? .protein
                : freq >= 0.6 ? .usual
                : budget.hasTarget && left.kcal > 0 && n.kcal <= left.kcal * 0.2 ? .light
                : .fits
            let after = Nutrition(kcal: left.kcal - n.kcal, protein: left.protein - n.protein, carbs: left.carbs - n.carbs, fat: left.fat - n.fat)
            return BudgetSuggestion(candidate: f, why: why, score: score, after: after)
        }
        return scored
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.candidate.name < $1.candidate.name }
            .filter { seen.insert($0.candidate.name.lowercased()).inserted }      // the same food saved twice shows once
            .prefix(limit).map { $0 }
    }
}

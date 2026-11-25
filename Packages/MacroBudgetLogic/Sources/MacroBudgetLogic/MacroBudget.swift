import Foundation
import NutritionCore

/// One macro's budget for the day: target, eaten, and what's left.
public struct BudgetLine: Equatable, Sendable {
    public var target: Double
    public var eaten: Double
    public init(target: Double, eaten: Double) { self.target = max(0, target); self.eaten = max(0, eaten) }

    /// What's left (negative once over).
    public var left: Double { target - eaten }
    public var isOver: Bool { target > 0 && eaten > target }
    /// How much of the target is used, 0...1 (capped; `isOver` says if it spilled).
    public var usedFraction: Double { target > 0 ? min(1, eaten / target) : 0 }
    /// How far past the target, as a share of it (0 when not over), for drawing the overflow.
    public var overFraction: Double { isOver ? min(1, (eaten - target) / target) : 0 }
}

/// Today's whole budget: calories and the three macros.
public struct MacroBudget: Equatable, Sendable {
    public var calories: BudgetLine
    public var protein: BudgetLine
    public var carbs: BudgetLine
    public var fat: BudgetLine
    public var hasTarget: Bool

    public init(target: Nutrition?, eaten: Nutrition) {
        let t = target ?? Nutrition()
        calories = BudgetLine(target: t.kcal, eaten: eaten.kcal)
        protein = BudgetLine(target: t.protein, eaten: eaten.protein)
        carbs = BudgetLine(target: t.carbs, eaten: eaten.carbs)
        fat = BudgetLine(target: t.fat, eaten: eaten.fat)
        hasTarget = target != nil && t.kcal > 0
    }

    /// What's left as a Nutrition (never below zero), for fitting foods into it.
    public var remaining: Nutrition {
        Nutrition(kcal: max(0, calories.left), protein: max(0, protein.left), carbs: max(0, carbs.left), fat: max(0, fat.left))
    }

    /// The budget after eating `n`.
    public func after(_ n: Nutrition) -> MacroBudget {
        var b = self
        b.calories.eaten += n.kcal; b.protein.eaten += n.protein; b.carbs.eaten += n.carbs; b.fat.eaten += n.fat
        return b
    }
}

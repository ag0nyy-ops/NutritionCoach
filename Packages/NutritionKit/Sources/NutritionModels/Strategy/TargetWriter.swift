import Foundation
import SwiftData
import NutritionCore

/// What the plan is right now: the active diet phase if there is one, otherwise the single goal.
public struct ActivePlan: Sendable, Equatable {
    public var kind: GoalKind
    /// Signed kg/week (negative = lose).
    public var rateKgPerWeek: Double
    public var goalKg: Double?
    public var phase: DietPhase?
}

public enum PlanResolver {
    public static func resolve(goalKind: GoalKind?, goalRateKgPerWeek: Double, goalKg: Double?, phases: [DietPhase], today: Date, calendar: Calendar = .current) -> ActivePlan? {
        if let p = PhasePlan.active(phases, on: today, calendar: calendar) {
            return ActivePlan(kind: p.kind.goalKind, rateKgPerWeek: p.rateKgPerWeek, goalKg: p.goalKg, phase: p)
        }
        guard let goalKind else { return nil }
        return ActivePlan(kind: goalKind, rateKgPerWeek: goalKind == .maintain ? 0 : goalRateKgPerWeek, goalKg: goalKg, phase: nil)
    }
}

/// Every write of a calorie/macro target goes through here, so the 900 kcal floor holds under every setting.
public enum TargetWriter {
    @discardableResult
    public static func write(kcal: Double, macros: MacroTargets, source: String, effectiveFrom: Date, context: ModelContext, calendar: Calendar = .current) -> DailyTarget {
        let day = calendar.startOfDay(for: effectiveFrom)
        let safe = max(StrategyLimits.absoluteMinKcal, kcal)
        let existing = (try? context.fetch(FetchDescriptor<DailyTarget>(predicate: #Predicate { $0.effectiveFrom == day }))) ?? []
        let t: DailyTarget
        if let e = existing.first { t = e; for extra in existing.dropFirst() { context.delete(extra) } }
        else { t = DailyTarget(effectiveFrom: day, kcal: safe, protein: macros.protein, carbs: macros.carbs, fat: macros.fat); context.insert(t) }
        t.kcal = safe; t.protein = macros.protein; t.carbs = macros.carbs; t.fat = macros.fat; t.source = source
        try? context.save()
        return t
    }

    /// A number typed by hand: accepted down to 900 (never lower), flagged below the coach floor, and a below-floor number
    /// starts aggressive mode. Returning to or above the floor ends it. Aggressive mode is never started any other way.
    @discardableResult
    public static func writeManual(kcal typed: Double, protein: Double, carbs: Double, fat: Double, coachFloor: Double, context: ModelContext,
                                   today: Date = .now, calendar: Calendar = .current) -> ManualTargetCheck {
        let check = ManualTarget.check(typed, coachFloor: coachFloor)
        write(kcal: check.kcal, macros: MacroTargets(protein: protein, carbs: carbs, fat: fat), source: "manual", effectiveFrom: today, context: context, calendar: calendar)
        if check.kcal < coachFloor {
            if StrategyStore.aggressiveStart == nil { StrategyStore.aggressiveStart = calendar.startOfDay(for: today) }
        } else {
            StrategyStore.aggressiveStart = nil
        }
        return check
    }

    public static func remove(id: UUID, context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<DailyTarget>(predicate: #Predicate { $0.id == id }))) ?? []
        all.forEach { context.delete($0) }
        try? context.save()
    }
}

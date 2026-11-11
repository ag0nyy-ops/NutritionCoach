import Foundation
import SwiftData
import NutritionCore

/// Applying a weekly check-in to the stored targets, and undoing it exactly. Lives here (not in the view) so it can be tested.
///
/// What a check-in replaced is remembered in UserDefaults, keyed by the check-in's id (the aggressive-cut start and the row a diet
/// break scheduled for its return day), so Undo can put everything back without any change to the SwiftData schema.
public enum CheckInApply {
    private static var d: UserDefaults { SharedStore.defaults }
    private static func aggressiveKey(_ id: UUID) -> String { "checkInPriorAggressive.\(id.uuidString)" }
    private static func returnKey(_ id: UUID) -> String { "checkInReturnTarget.\(id.uuidString)" }

    private static func targetID(on day: Date, context: ModelContext) -> UUID? {
        (try? context.fetch(FetchDescriptor<DailyTarget>(predicate: #Predicate { $0.effectiveFrom == day })))?.first?.id
    }

    /// Writes the check-in's targets for today. `typed` = a number you typed in Tweak (may start aggressive mode); otherwise a coach
    /// proposal (never below the floor, and it ends any aggressive cut once at or above it). `old` is the target in force before.
    public static func apply(_ c: CheckIn, kcal: Double, macros: MacroTargets, source: String, typed: Bool, coachFloor: Double, old: DailyTarget?,
                             context: ModelContext, today: Date = .now, calendar: Calendar = .current) {
        c.oldProtein = old?.protein ?? 0; c.oldCarbs = old?.carbs ?? 0; c.oldFat = old?.fat ?? 0; c.oldSource = old?.source ?? ""; c.oldKcal = old?.kcal ?? c.oldKcal
        d.set(StrategyStore.aggressiveStart?.timeIntervalSince1970 ?? 0, forKey: aggressiveKey(c.id))          // so Undo restores the counter exactly
        if typed {
            TargetWriter.writeManual(kcal: kcal, protein: macros.protein, carbs: macros.carbs, fat: macros.fat, coachFloor: coachFloor, context: context, today: today, calendar: calendar)
        } else {
            TargetWriter.write(kcal: kcal, macros: macros, source: source, effectiveFrom: today, context: context, calendar: calendar)
            if kcal >= coachFloor { StrategyStore.aggressiveStart = nil }
        }
        c.appliedTargetID = targetID(on: calendar.startOfDay(for: today), context: context)
        c.newKcal = kcal
        c.accepted = true
        try? context.save()
    }

    /// A few days at maintenance, then back to `returnKcal`. The return row is only written when nothing is already scheduled
    /// for that day (a phase boundary or a typed target is never replaced).
    public static func dietBreak(_ c: CheckIn, kcal: Double, macros: MacroTargets, days: Int, returnKcal: Double, returnMacros: MacroTargets, coachFloor: Double,
                                 old: DailyTarget?, context: ModelContext, today: Date = .now, calendar: Calendar = .current) {
        apply(c, kcal: kcal, macros: macros, source: "dietBreak", typed: false, coachFloor: coachFloor, old: old, context: context, today: today, calendar: calendar)
        guard let back = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: today)) else { return }
        guard ((try? context.fetch(FetchDescriptor<DailyTarget>(predicate: #Predicate { $0.effectiveFrom == back }))) ?? []).isEmpty else { return }
        let t = TargetWriter.write(kcal: returnKcal, macros: returnMacros, source: "plan", effectiveFrom: back, context: context, calendar: calendar)
        d.set(t.id.uuidString, forKey: returnKey(c.id))
    }

    /// Puts back the target that was in force, removes any row the check-in added, and restores the aggressive counter as it was.
    public static func undo(_ c: CheckIn, coachFloor: Double, context: ModelContext, today: Date = .now, calendar: Calendar = .current) {
        if let id = c.appliedTargetID { TargetWriter.remove(id: id, context: context) }
        if let s = d.string(forKey: returnKey(c.id)), let id = UUID(uuidString: s) { TargetWriter.remove(id: id, context: context) }
        if c.accepted == true, c.oldKcal > 0 {
            TargetWriter.write(kcal: c.oldKcal, macros: MacroTargets(protein: c.oldProtein, carbs: c.oldCarbs, fat: c.oldFat), source: c.oldSource.isEmpty ? "plan" : c.oldSource,
                               effectiveFrom: today, context: context, calendar: calendar)
            if let prior = d.object(forKey: aggressiveKey(c.id)) as? Double {
                StrategyStore.aggressiveStart = prior == 0 ? nil : Date(timeIntervalSince1970: prior)
            } else if c.oldKcal < coachFloor, StrategyStore.aggressiveStart == nil {          // a check-in from before this was remembered
                StrategyStore.aggressiveStart = calendar.startOfDay(for: today)
            }
        }
        d.removeObject(forKey: aggressiveKey(c.id)); d.removeObject(forKey: returnKey(c.id))
        c.appliedTargetID = nil; c.accepted = nil
        try? context.save()
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Writes the new targets when a diet phase begins, and when the last one ends and the goal's own plan takes over again.
/// A phase boundary is a planned switch (not a check-in), so the whole change lands at once, but through the same planner as
/// everything else: rate cap and coach floor apply. A typed aggressive cut in progress is left alone.
@MainActor enum PhaseSync {
    static func run(context: ModelContext) async {
        let phases = StrategyStore.phases
        let last = SharedStore.defaults.string(forKey: SettingsKey.lastPhaseApplied)
        let transition = PhasePlan.transition(phases, lastApplied: last, on: .now)
        guard transition != .none else { return }
        await ExpenditureModel.shared.refresh(context)
        let snap = ExpenditureModel.shared.snapshot
        guard let expenditure = snap.latest?.smoothed, let weight = snap.trend.last?.trendKg else { return }
        let goals = (try? context.fetch(FetchDescriptor<Goal>(predicate: #Predicate { $0.isActive }))) ?? []
        let targets = (try? context.fetch(FetchDescriptor<DailyTarget>())) ?? []
        // A goal plan ends in maintenance: once its last block is over, don't fall back into the cut.
        if transition == .ended, let g = goals.first, PhasePlan.sorted(phases).last?.id.uuidString == SharedStore.defaults.string(forKey: SettingsKey.goalPlanEnd) {
            g.kind = .maintain; g.goalKg = weight; g.rateKgPerWeek = 0
            try? context.save()
        }
        let st = StrategyState.make(goal: goals.first, targets: targets, snapshot: snap)
        if case .active = st.aggressive { return }                                  // retried after the aggressive cut ends
        switch transition {
        case .start(let phase):
            let o = PhasePlan.outcome(for: phase, expenditure: expenditure, weightKg: weight, coachFloor: st.coachFloor)
            TargetWriter.write(kcal: o.kcal, macros: MacroSplit.compute(kcal: o.kcal, weightKg: weight, settings: StrategyStore.macros), source: "phase", effectiveFrom: .now, context: context)
            StrategyStore.aggressiveStart = nil
            SharedStore.defaults.set(phase.id.uuidString, forKey: SettingsKey.lastPhaseApplied)
        case .ended:
            // the last phase is over (or was deleted): go back to the goal's plan once. No goal means nothing to resume, so the targets stay.
            if let o = st.outcome {
                TargetWriter.write(kcal: o.kcal, macros: MacroSplit.compute(kcal: o.kcal, weightKg: weight, settings: StrategyStore.macros), source: "plan", effectiveFrom: .now, context: context)
                StrategyStore.aggressiveStart = nil
            }
            SharedStore.defaults.removeObject(forKey: SettingsKey.lastPhaseApplied)
        case .none: break
        }
    }
}

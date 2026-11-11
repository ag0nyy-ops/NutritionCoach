import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Everything the Strategy screens need, derived from the stored goal, targets, profile and the expenditure estimate.
struct StrategyState {
    var unit: WeightUnit
    var weightKg: Double?                 // trend weight through yesterday
    var actualRateKg: Double?             // 14-day trend rate, signed
    var plan: ActivePlan?
    var profile: SeedProfile?
    var bmr: Double?
    var coachFloor: Double
    var expenditure: Double?
    var expenditureState: ExpenditureResult.State?
    var confidence: ConfidenceLevel?
    var target: DailyTarget?              // the stored (weekly-average) target in force today
    var aggressive: AggressiveStatus
    var macros: MacroSettings
    var outcome: TargetOutcome?           // what the plan alone would set at the current expenditure

    @MainActor static func make(goal: Goal?, targets: [DailyTarget], snapshot: ExpenditureSnapshot, now: Date = .now) -> StrategyState {
        let cal = Calendar.current
        let unit = TrendSettings.unit
        let weight = snapshot.trend.last?.trendKg
        let profile = EnergyProfile.load()
        let bmr = (profile != nil && weight != nil) ? ExpenditureSeed.bmr(sex: profile!.sex, weightKg: weight!, heightCm: profile!.heightCm, age: profile!.age(on: now)) : nil
        let floor = StrategyLimits.coachFloor(bmr: bmr)
        if let weight { StrategyStore.lastTrendKg = weight }
        let plan = PlanResolver.resolve(goalKind: goal?.kind, goalRateKgPerWeek: goal?.rateKgPerWeek ?? 0, goalKg: goal.flatMap { $0.kind == .maintain ? nil : $0.goalKg }, phases: StrategyStore.phases, today: now)
        let target = targets.baseTarget(on: now)
        // A below-floor target with no recorded start (set before this existed) starts its 7-day counter now, so it can expire instead of sitting at "day 1" forever.
        if let t = target, t.kcal < floor, StrategyStore.aggressiveStart == nil { StrategyStore.aggressiveStart = cal.startOfDay(for: now) }
        let aggressive = AggressiveMode.status(targetKcal: target?.kcal, coachFloor: floor, startedOn: StrategyStore.aggressiveStart, today: now, calendar: cal)
        let exp = snapshot.latest?.smoothed
        var outcome: TargetOutcome?
        if let exp, let plan, let weight {
            outcome = TargetPlanner.plan(expenditure: exp, kind: plan.kind, requestedRateKgPerWeek: plan.rateKgPerWeek, weightKg: weight, coachFloor: floor)
        }
        return StrategyState(unit: unit, weightKg: weight, actualRateKg: TrendWeight.rate(snapshot.trend)?.kgPerWeek, plan: plan, profile: profile, bmr: bmr,
                             coachFloor: floor, expenditure: exp, expenditureState: snapshot.latest?.state, confidence: snapshot.latest?.confidence.level,
                             target: target, aggressive: aggressive, macros: StrategyStore.macros, outcome: outcome)
    }

    func checkInInput(snapshot: ExpenditureSnapshot) -> CheckInInput? {
        guard let latest = snapshot.latest, let plan, let target else { return nil }
        return CheckInBuilder.input(latest: latest, weekAgo: snapshot.weekAgo, trend: snapshot.trend, kind: plan.kind, planRateKgPerWeek: plan.rateKgPerWeek,
                                    goalKg: plan.goalKg, currentKcal: target.kcal, currentMacros: MacroTargets(protein: target.protein, carbs: target.carbs, fat: target.fat),
                                    macroSettings: macros, bmr: bmr, aggressive: aggressive, unit: unit)
    }

    var rateText: String { plan.map { Fmt.rate($0.rateKgPerWeek, unit) } ?? "—" }
}

extension Collection where Element == DailyTarget {
    /// The stored target in force on `day`, before any calorie schedule is applied.
    func baseTarget(on day: Date) -> DailyTarget? {
        filter { $0.effectiveFrom <= day.addingTimeInterval(86_399) }.max { $0.effectiveFrom < $1.effectiveFrom }
    }
}

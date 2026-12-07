import XCTest
@testable import NutritionCore

final class TargetPlannerTests: XCTestCase {
    private let lb = WeightUnit.kgPerLb

    func test_cutSubtractsTheOffsetTheRateImplies() {
        // 1 lb/wk ≈ 500 kcal/day
        let t = TargetPlanner.plan(expenditure: 2800, kind: .lose, requestedRateKgPerWeek: -1 * lb, weightKg: 85, coachFloor: 1500)
        XCTAssertEqual(t.kcal, 2300, accuracy: 5)
        XCTAssertEqual(t.offsetKcal, -500, accuracy: 6)
        XCTAssertFalse(t.rateCapped); XCTAssertFalse(t.floorLimited)
        XCTAssertEqual(t.effectiveRateKgPerWeek, -1 * lb, accuracy: 1e-9)
    }

    func test_signFollowsTheGoalKind() {
        let a = TargetPlanner.plan(expenditure: 2800, kind: .lose, requestedRateKgPerWeek: +0.4, weightKg: 85, coachFloor: 1500)
        XCTAssertLessThan(a.kcal, 2800)
        let b = TargetPlanner.plan(expenditure: 2800, kind: .gain, requestedRateKgPerWeek: -0.2, weightKg: 85, coachFloor: 1500)
        XCTAssertGreaterThan(b.kcal, 2800)
        let c = TargetPlanner.plan(expenditure: 2803, kind: .maintain, requestedRateKgPerWeek: -0.5, weightKg: 85, coachFloor: 1500)
        XCTAssertEqual(c.kcal, 2805)
        XCTAssertEqual(c.effectiveRateKgPerWeek, 0)
    }

    func test_cutRateIsCappedAtOneAndAHalfPercentOfBodyWeight() {
        let t = TargetPlanner.plan(expenditure: 3200, kind: .lose, requestedRateKgPerWeek: -2.0, weightKg: 80, coachFloor: 1500)
        XCTAssertTrue(t.rateCapped)
        XCTAssertEqual(t.effectiveRateKgPerWeek, -1.2, accuracy: 1e-9)
        XCTAssertEqual(t.maxRateKgPerWeek, 1.2, accuracy: 1e-9)
        XCTAssertEqual(t.kcal, 3200 - 1.2 * 1100, accuracy: 5)
    }

    func test_aOneKiloAWeekCutIsAllowedForAnEightyKiloPerson() {
        // 2.2 lb a week at 80 kg is 1.25%: no cap, flagged as fast
        let t = TargetPlanner.plan(expenditure: 2800, kind: .lose, requestedRateKgPerWeek: -1.0, weightKg: 80, coachFloor: StrategyLimits.coachFloor(bmr: 1800))
        XCTAssertFalse(t.rateCapped); XCTAssertFalse(t.floorLimited)
        XCTAssertEqual(t.effectiveRateKgPerWeek, -1.0, accuracy: 1e-9)
        XCTAssertTrue(StrategyLimits.isFastCut(kind: .lose, kgPerWeek: 1.0, weightKg: 80))
        XCTAssertFalse(StrategyLimits.isFastCut(kind: .lose, kgPerWeek: 0.8, weightKg: 80))
        XCTAssertFalse(StrategyLimits.isFastCut(kind: .gain, kgPerWeek: 1.0, weightKg: 80))
    }

    func test_bulkRateIsCappedAtHalfAPercent() {
        let t = TargetPlanner.plan(expenditure: 2800, kind: .gain, requestedRateKgPerWeek: 1.0, weightKg: 80, coachFloor: 1500)
        XCTAssertTrue(t.rateCapped)
        XCTAssertEqual(t.effectiveRateKgPerWeek, 0.4, accuracy: 1e-9)
    }

    func test_exactlyAtTheCapIsNotCapped() {
        XCTAssertFalse(TargetPlanner.plan(expenditure: 3200, kind: .lose, requestedRateKgPerWeek: -1.2, weightKg: 80, coachFloor: 1500).rateCapped)
    }

    func test_floorCapsTheRateInsteadOfTheCalories() {
        // expenditure 2000, a 0.8 kg/wk cut would be ~1,120 kcal; the floor is 1,800, so the real rate is smaller
        let t = TargetPlanner.plan(expenditure: 2000, kind: .lose, requestedRateKgPerWeek: -0.8, weightKg: 80, coachFloor: 1800)
        XCTAssertEqual(t.kcal, 1800)
        XCTAssertTrue(t.floorLimited)
        XCTAssertEqual(t.effectiveRateKgPerWeek, -200.0 * 7 / 7700, accuracy: 1e-9)
        XCTAssertGreaterThan(t.effectiveRateKgPerWeek, -0.8)
    }

    func test_coachFloorIsTheHigherOf1200AndThreeQuartersOfBMR() {
        XCTAssertEqual(StrategyLimits.coachFloor(bmr: nil), 1200)
        XCTAssertEqual(StrategyLimits.coachFloor(bmr: 1500), 1200)
        XCTAssertEqual(StrategyLimits.coachFloor(bmr: 2400), 1800)
        XCTAssertEqual(StrategyLimits.coachFloor(bmr: 2373.3), 1780)        // 1,779.98: rounded up, never down
    }

    func test_nothingEverComesOutBelowTheFloor() {
        for e in stride(from: 900.0, through: 4000, by: 100) {
            for rate in stride(from: 0.0, through: 1.5, by: 0.1) {
                for floor in [1200.0, 1500, 1780, 2000] {
                    for kind in [GoalKind.lose, .maintain, .gain] {
                        let t = TargetPlanner.plan(expenditure: e, kind: kind, requestedRateKgPerWeek: rate, weightKg: 80, coachFloor: floor)
                        XCTAssertGreaterThanOrEqual(t.kcal, floor, "e=\(e) rate=\(rate) floor=\(floor) \(kind)")
                    }
                }
            }
        }
    }

    func test_expenditureBelowTheFloorReportsTheTrueRate() {
        // eating at the floor when expenditure is under it is actually a surplus; the preview must say so
        let t = TargetPlanner.plan(expenditure: 1100, kind: .lose, requestedRateKgPerWeek: -0.4, weightKg: 60, coachFloor: 1200)
        XCTAssertEqual(t.kcal, 1200)
        XCTAssertGreaterThan(t.effectiveRateKgPerWeek, 0)
    }

    func test_offsetRoundTrip() {
        XCTAssertEqual(StrategyLimits.rateKgPerWeek(offsetKcal: StrategyLimits.offsetKcal(rateKgPerWeek: -0.45)), -0.45, accuracy: 1e-12)
    }
}

final class ManualTargetTests: XCTestCase {
    func test_acceptsAnythingDownToNineHundred() {
        XCTAssertEqual(ManualTarget.check(2000, coachFloor: 1800), ManualTargetCheck(kcal: 2000, level: .ok))
        XCTAssertEqual(ManualTarget.check(1800, coachFloor: 1800).level, .ok)
        XCTAssertEqual(ManualTarget.check(1500, coachFloor: 1800), ManualTargetCheck(kcal: 1500, level: .belowCoachFloor))
        XCTAssertEqual(ManualTarget.check(900, coachFloor: 1800), ManualTargetCheck(kcal: 900, level: .belowCoachFloor))
    }

    func test_neverGoesBelowNineHundredWhateverIsTyped() {
        for typed in [899.0, 850, 500, 100, 0, -300] {
            let c = ManualTarget.check(typed, coachFloor: 1500)
            XCTAssertEqual(c.kcal, 900)
            XCTAssertEqual(c.level, .raisedToMinimum)
        }
    }
}

final class AggressiveModeTests: XCTestCase {
    private func status(target: Double?, start: Date?, today: Int) -> AggressiveStatus {
        AggressiveMode.status(targetKcal: target, coachFloor: 1800, startedOn: start, today: day(today), calendar: cal)
    }

    func test_counterRunsDayOneToSevenThenExpires() {
        XCTAssertEqual(status(target: 1400, start: day(0), today: 0), .active(day: 1))
        XCTAssertEqual(status(target: 1400, start: day(0), today: 2), .active(day: 3))
        XCTAssertEqual(status(target: 1400, start: day(0), today: 6), .active(day: 7))
        XCTAssertEqual(status(target: 1400, start: day(0), today: 7), .expired(day: 8))
        XCTAssertEqual(status(target: 1400, start: day(0), today: 20), .expired(day: 21))      // never auto-extended or reset
    }

    func test_offAtOrAboveTheFloor() {
        XCTAssertEqual(status(target: 1800, start: day(0), today: 3), .off)
        XCTAssertEqual(status(target: 2400, start: day(0), today: 3), .off)
        XCTAssertEqual(status(target: nil, start: nil, today: 3), .off)
    }

    func test_belowFloorWithNoRecordedStartCountsAsDayOne() {
        XCTAssertEqual(status(target: 1500, start: nil, today: 5), .active(day: 1))
    }
}

final class MacroSplitTests: XCTestCase {
    func test_proteinByBodyWeightFatFloorCarbsFill() {
        var s = MacroSettings(); s.capFat = true
        let m = MacroSplit.compute(kcal: 2300, weightKg: 80, settings: s)
        XCTAssertEqual(m.protein, 176)                       // 2.2 g/kg
        XCTAssertEqual(m.fat, 64)                            // 0.8 g/kg floor
        XCTAssertEqual(m.carbs, (2300 - 4 * 176 - 9 * 64) / 4, accuracy: 1)
        XCTAssertEqual(m.kcal, 2300, accuracy: 8)
    }

    func test_presetsSetFatAboveTheFloor() {
        var s = MacroSettings(); s.capFat = false
        s.preset = .balanced; XCTAssertEqual(MacroSplit.compute(kcal: 2300, weightKg: 80, settings: s).fat, (0.27 * 2300 / 9).rounded())
        s.preset = .lowFat;   XCTAssertEqual(MacroSplit.compute(kcal: 2300, weightKg: 80, settings: s).fat, 64)      // floor wins
        s.preset = .lowCarb;  XCTAssertEqual(MacroSplit.compute(kcal: 2300, weightKg: 80, settings: s).fat, (0.45 * 2300 / 9).rounded())
        s.preset = .custom; s.customFatPerKg = 1.0; XCTAssertEqual(MacroSplit.compute(kcal: 2300, weightKg: 80, settings: s).fat, 80)
        let lowCarb = MacroSplit.compute(kcal: 2300, weightKg: 80, settings: { var x = s; x.preset = .lowCarb; return x }())
        let balanced = MacroSplit.compute(kcal: 2300, weightKg: 80, settings: { var x = s; x.preset = .balanced; return x }())
        XCTAssertLessThan(lowCarb.carbs, balanced.carbs)
    }

    func test_cappingFatHoldsItAtTheFloor() {
        var s = MacroSettings(); s.preset = .lowCarb
        s.capFat = true;  let capped = MacroSplit.compute(kcal: 2600, weightKg: 80, settings: s)
        s.capFat = false; let open = MacroSplit.compute(kcal: 2600, weightKg: 80, settings: s)
        XCTAssertEqual(capped.fat, 64)
        XCTAssertGreaterThan(open.fat, capped.fat)
        XCTAssertGreaterThan(capped.carbs, open.carbs)
    }

    func test_proteinIsCappedAtFortyPercentOfCaloriesNormally() {
        let m = MacroSplit.compute(kcal: 1200, weightKg: 80, settings: MacroSettings())
        XCTAssertEqual(m.protein, 120)
        XCTAssertGreaterThanOrEqual(m.carbs, 0)
    }

    func test_aggressiveModeKeepsProteinAtTheNormalGramsPerKg() {
        let m = MacroSplit.compute(kcal: 900, weightKg: 80, settings: MacroSettings(), protectProtein: true)
        XCTAssertEqual(m.protein, 176)
        XCTAssertEqual(m.carbs, 0)
        XCTAssertGreaterThanOrEqual(m.fat, 24)               // never squeezed below 0.3 g/kg
        let normal = MacroSplit.compute(kcal: 900, weightKg: 80, settings: MacroSettings(), protectProtein: false)
        XCTAssertLessThan(normal.protein, m.protein)         // without protection the split WOULD cut protein: that's what's being prevented
    }

    func test_neverNegative() {
        for kcal in stride(from: 900.0, through: 4000, by: 50) {
            for w in [45.0, 70, 100, 140] {
                for p in [true, false] {
                    let m = MacroSplit.compute(kcal: kcal, weightKg: w, settings: MacroSettings(), protectProtein: p)
                    XCTAssertGreaterThanOrEqual(m.protein, 0); XCTAssertGreaterThanOrEqual(m.carbs, 0); XCTAssertGreaterThanOrEqual(m.fat, 0)
                }
            }
        }
    }
}

final class CalorieScheduleTests: XCTestCase {
    private func week(_ s: CalorieSchedule, base: Double, floor: Double = 1200) -> [Double] { (1...7).map { s.kcal(base: base, weekday: $0, floor: floor) } }

    func test_evenIsFlat() {
        XCTAssertEqual(week(CalorieSchedule(), base: 2200), Array(repeating: 2200, count: 7))
    }

    func test_trainingDaysAreHigherAndTheWeeklyTotalIsUnchanged() {
        let w = week(CalorieSchedule(kind: .training, trainingWeekdays: [2, 4, 6], bumpKcal: 200), base: 2200)
        XCTAssertEqual(w[1], 2400); XCTAssertEqual(w[3], 2400); XCTAssertEqual(w[5], 2400)
        XCTAssertEqual(w.reduce(0, +), 7 * 2200, accuracy: 1e-9)
        XCTAssertLessThan(w[0], 2200)
        XCTAssertEqual(w[0], 2200 - 200 * 3.0 / 4)
    }

    func test_restDaysNeverDropBelowTheFloor() {
        let s = CalorieSchedule(kind: .training, trainingWeekdays: [2, 3, 4, 5, 6], bumpKcal: 400)
        let w = week(s, base: 1300, floor: 1200)
        XCTAssertTrue(w.allSatisfy { $0 >= 1200 - 1e-9 })
        XCTAssertEqual(w.reduce(0, +), 7 * 1300, accuracy: 1e-6)
    }

    func test_noTrainingDaysOrAllDaysIsEven() {
        XCTAssertEqual(week(CalorieSchedule(kind: .training, trainingWeekdays: [], bumpKcal: 300), base: 2000), Array(repeating: 2000, count: 7))
        XCTAssertEqual(week(CalorieSchedule(kind: .training, trainingWeekdays: Set(1...7), bumpKcal: 300), base: 2000), Array(repeating: 2000, count: 7))
    }
}

final class PhaseTests: XCTestCase {
    private let cutStart = cal.date(from: DateComponents(year: 2026, month: 10, day: 6))!
    private func plan() -> [DietPhase] {
        let cut = DietPhase(kind: .cut, start: cutStart, weeks: 12, goalKg: 79.4)
        let maintain = DietPhase(kind: .maintain, start: cal.date(from: DateComponents(year: 2026, month: 12, day: 29))!, weeks: 4)
        let bulk = DietPhase(kind: .leanBulk, start: cal.date(from: DateComponents(year: 2027, month: 1, day: 26))!, weeks: 12, goalKg: 80.8)
        return [bulk, cut, maintain]                                            // deliberately out of order
    }
    private func d(_ y: Int, _ m: Int, _ dd: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: dd))! }

    func test_phaseRangesMatchTheDesign() {
        let p = PhasePlan.sorted(plan())
        XCTAssertEqual(p[0].end(calendar: cal), d(2026, 12, 28))                // "Oct 6 – Dec 28", 12 weeks
        XCTAssertEqual(p[1].end(calendar: cal), d(2027, 1, 25))                 // "Dec 29 – Jan 25", 4 weeks
        XCTAssertEqual(p[2].end(calendar: cal), d(2027, 4, 19))               // "Jan 26 – Apr 19"
    }

    func test_activePhaseAtAndAroundBoundaries() {
        let p = plan()
        XCTAssertNil(PhasePlan.active(p, on: d(2026, 10, 5), calendar: cal))
        XCTAssertEqual(PhasePlan.active(p, on: d(2026, 10, 6), calendar: cal)?.kind, .cut)
        XCTAssertEqual(PhasePlan.active(p, on: d(2026, 12, 28), calendar: cal)?.kind, .cut)       // last day of the cut
        XCTAssertEqual(PhasePlan.active(p, on: d(2026, 12, 29), calendar: cal)?.kind, .maintain)  // first day of maintenance
        XCTAssertEqual(PhasePlan.active(p, on: d(2027, 1, 26), calendar: cal)?.kind, .leanBulk)
        XCTAssertEqual(PhasePlan.active(p, on: d(2027, 4, 19), calendar: cal)?.kind, .leanBulk)
        XCTAssertNil(PhasePlan.active(p, on: d(2027, 4, 20), calendar: cal))
        XCTAssertEqual(PhasePlan.active(p, on: d(2026, 12, 28).addingTimeInterval(20 * 3600), calendar: cal)?.kind, .cut)    // time of day doesn't matter
    }

    func test_validation() {
        XCTAssertEqual(PhasePlan.issues(plan(), calendar: cal), [])
        var overlap = plan(); overlap[1].weeks = 14
        XCTAssertTrue(PhasePlan.issues(overlap, calendar: cal).contains { $0.contains("overlaps") })
        let bad = [DietPhase(kind: .cut, start: cutStart, weeks: 0, rateKgPerWeek: +0.3)]
        XCTAssertTrue(PhasePlan.issues(bad, calendar: cal).contains { $0.contains("at least 1 week") })
        XCTAssertTrue(PhasePlan.issues(bad, calendar: cal).contains { $0.contains("negative rate") })
        XCTAssertTrue(PhasePlan.issues([DietPhase(kind: .leanBulk, start: cutStart, weeks: 4, rateKgPerWeek: -0.1)], calendar: cal).contains { $0.contains("positive rate") })
    }

    func test_upcomingBoundaries() {
        let b = PhasePlan.upcomingBoundaries(plan(), after: d(2026, 11, 9), calendar: cal)
        XCTAssertEqual(b, [d(2026, 12, 29), d(2027, 1, 26)])
    }

    func test_projectionFollowsEachPhaseAndStopsAtItsGoal() {
        let pts = PhasePlan.projection(plan(), today: d(2026, 11, 9), currentKg: 83.5, calendar: cal)
        XCTAssertEqual(pts.first!.kg, 83.5)
        XCTAssertEqual(pts.last!.day, d(2027, 4, 19))
        // 7 weeks of −0.45 kg/wk from 83.5 kg: 80.35 on Dec 28, still above the 79.4 goal
        let atCutEnd = pts.first { $0.day == d(2026, 12, 28) }!.kg
        XCTAssertEqual(atCutEnd, 83.5 - 0.45 * 7, accuracy: 0.01)
        // maintenance is flat
        let a = pts.first { $0.day == d(2026, 12, 29) }!.kg, b = pts.first { $0.day == d(2027, 1, 25) }!.kg
        XCTAssertEqual(a, b, accuracy: 1e-9)
        // the bulk rises, ending at the goal or at the rate × weeks, whichever comes first
        XCTAssertGreaterThan(pts.last!.kg, b)
        XCTAssertLessThanOrEqual(pts.last!.kg, 80.8 + 1e-9)
        // continuous: no day-to-day jump bigger than the fastest rate
        for (x, y) in zip(pts, pts.dropFirst()) { XCTAssertLessThan(abs(y.kg - x.kg), 0.1) }
    }

    func test_aPhaseHoldsWeightOnceItsGoalIsReached() {
        var p = plan(); p[1].goalKg = 82.0                                   // the cut stops at 82 kg
        let pts = PhasePlan.projection(p, today: d(2026, 11, 9), currentKg: 83.5, calendar: cal)
        let atEnd = pts.first { $0.day == d(2026, 12, 28) }!.kg
        XCTAssertEqual(atEnd, 82.0, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(pts.map(\.kg).prefix { $0 != atEnd }.min() ?? 82, 82.0 - 1e-9)     // never overshoots
    }

    func test_targetsSwitchAtTheBoundary() {
        let p = PhasePlan.sorted(plan())
        let cutT = PhasePlan.outcome(for: p[0], expenditure: 2800, weightKg: 82, coachFloor: 1500)
        let maintainT = PhasePlan.outcome(for: p[1], expenditure: 2800, weightKg: 79.4, coachFloor: 1500)
        let bulkT = PhasePlan.outcome(for: p[2], expenditure: 2800, weightKg: 79.4, coachFloor: 1500)
        XCTAssertLessThan(cutT.kcal, 2800)
        XCTAssertEqual(maintainT.kcal, 2800)
        XCTAssertGreaterThan(bulkT.kcal, 2800)
        XCTAssertEqual(bulkT.offsetKcal, 0.11 * 1100, accuracy: 6)                     // ≈ +120 kcal, like the design's "~125"
    }

    func test_phaseTargetsStillRespectTheCapAndTheFloor() {
        let harsh = DietPhase(kind: .cut, start: cutStart, weeks: 8, rateKgPerWeek: -1.6)
        let t = PhasePlan.outcome(for: harsh, expenditure: 2000, weightKg: 75, coachFloor: 1800)
        XCTAssertTrue(t.rateCapped)
        XCTAssertGreaterThanOrEqual(t.kcal, 1800)
        XCTAssertTrue(t.floorLimited)
    }

    func test_emptyPlanHasNoProjection() {
        XCTAssertTrue(PhasePlan.projection([], today: cutStart, currentKg: 80, calendar: cal).isEmpty)
    }
}

// MARK: - check-in with synthetic weeks

final class CheckInTests: XCTestCase {
    private let planCut = -0.45                       // kg/wk, ≈ −1 lb
    /// The floor is 75% of BMR rounded up to 5, so a BMR of 2,532 (75% = 1,899) puts it at 1,900.
    private let floor1900BMR = 2532.0

    private func input(_ sim: Sim, end: Int = 69, currentKcal: Double, planRate: Double = -0.45, kind: GoalKind = .lose, goalKg: Double? = nil,
                       bmr: Double? = nil, aggressive: AggressiveStatus = .off) -> CheckInInput {
        let (days, ws) = sim.run()
        let trend = TrendWeight.compute(ws, through: day(end, hour: 0), calendar: cal)
        let ex = ExpenditureInput(days: days, trend: trend, profile: nil)
        let cfg = ExpenditureConfig(unit: .kg)
        let latest = ExpenditureEngine.estimate(endingOn: day(end, hour: 0), previous: nil, input: ex, config: cfg, calendar: cal)
        let weekAgo = ExpenditureEngine.estimate(endingOn: day(end - 7, hour: 0), previous: nil, input: ex, config: cfg, calendar: cal)
        return CheckInBuilder.input(latest: latest, weekAgo: weekAgo, trend: trend, kind: kind, planRateKgPerWeek: planRate, goalKg: goalKg, currentKcal: currentKcal,
                                    currentMacros: nil, macroSettings: MacroSettings(), bmr: bmr, aggressive: aggressive, unit: .lb)!
    }

    func test_onPlanKeepsTargets() {
        // true expenditure 2800, eating the 2,300 target: losing about 0.45 kg/wk, exactly the plan
        let i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4), currentKcal: 2300)
        let p = CheckInEngine.propose(i)
        // CALCULATION CHANGE: the expenditure's weight change is a 28-day regression, about 70 kcal/day of noise at 0.4 kg of scale noise
        XCTAssertLessThanOrEqual(abs(p.deltaKcal), 100, p.headline)
        XCTAssertFalse(p.flags.contains(.trendTooFast)); XCTAssertFalse(p.flags.contains(.badLogging))
        XCTAssertFalse(p.reasons.isEmpty)
    }

    func test_stalledLowersCaloriesByNoMoreThanTheStepLimit() {
        // the target was set from an old, too-high expenditure; actual expenditure is 2300 and weight is flat on 2,300
        let i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4), currentKcal: 2300)
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.action, .adjust)
        XCTAssertEqual(p.deltaKcal, -150, accuracy: 1, "a 500 kcal gap still moves only 150 per check-in")
        XCTAssertTrue(p.flags.contains(.trendTooSlow))
        XCTAssertTrue(p.reasons.contains { $0.contains("first step") })
    }

    func test_losingTooFastSaysSoAndSuggestsEatingMore() {
        // expenditure 2800, eating 1,800: losing ~0.9 kg/wk against a 0.45 plan, with the target still 2,300
        let i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 1800 }, weighNoise: 0.4), currentKcal: 2300)
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.trendTooFast))
        XCTAssertGreaterThan(p.deltaKcal, 0, "must suggest eating more, never less")
        XCTAssertLessThanOrEqual(p.deltaKcal, 150)
        XCTAssertTrue(p.headline.lowercased().contains("faster"))
        XCTAssertTrue(p.reasons.joined().contains("eat a bit more"))
    }

    func test_badLoggingChangesNothing() {
        let i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4, logged: { !(63...66).contains($0) }), currentKcal: 2300)
        XCTAssertEqual(i.weekCompleteDays, 3)
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.action, .keep)
        XCTAssertEqual(p.deltaKcal, 0)
        XCTAssertTrue(p.flags.contains(.badLogging))
        XCTAssertTrue(p.reasons.joined().contains("3 of the last 7"))
    }

    func test_thinDataLimitsTheStepToSeventyFive() {
        // only 18 complete days in the window (< 21)
        let i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4, logged: { $0 >= 52 }), currentKcal: 2300)
        XCTAssertLessThan(i.completeDays, 21)
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.deltaKcal, -75, accuracy: 1)
        XCTAssertTrue(p.flags.contains(.limitedData) || p.flags.contains(.lowConfidence))
        XCTAssertTrue(p.reasons.joined().contains("±75"))
    }

    func test_lowConfidenceLimitsTheStepAndSaysSo() {
        var i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4), currentKcal: 2300)
        i.confidence = .low
        let p = CheckInEngine.propose(i)
        XCTAssertLessThanOrEqual(abs(p.deltaKcal), 75)
        XCTAssertTrue(p.flags.contains(.lowConfidence))
        XCTAssertTrue(p.reasons.joined().contains("Low"))
    }

    func test_seededExpenditureKeepsTargets() {
        var i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }), currentKcal: 2400)
        i.expenditureState = .seeded
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.action, .keep); XCTAssertEqual(p.newKcal, 2400)
        XCTAssertTrue(p.flags.contains(.seeded))
    }

    func test_neverProposesBelowTheCoachFloor() {
        // BMR 2,532 makes the floor 1,900 (75%, rounded up to 5); expenditure ~2,300 and a hard cut would want far less
        let i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4), currentKcal: 1950, bmr: floor1900BMR)
        let p = CheckInEngine.propose(i)
        XCTAssertGreaterThanOrEqual(p.newKcal, 1900)
        XCTAssertTrue(p.flags.contains(.floorApplied))
        XCTAssertTrue(p.reasons.joined().contains("1,900"))
    }

    func test_aGoalRateTheFloorForbidsReportsTheRealRate() {
        var i = input(Sim(tdee: 2300, startKg: 90, length: 70, intake: { _ in 2300 }, weighNoise: 0.4), currentKcal: 1900, planRate: -0.9, bmr: floor1900BMR)
        i.actualRateKgPerWeek = -0.1
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.floorApplied))
        XCTAssertTrue(p.reasons.joined().contains("real rate"))
        XCTAssertGreaterThan(p.impliedRateKgPerWeek, -0.9)
    }

    func test_rateCapIsReported() {
        let i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 2300 }), currentKcal: 2300, planRate: -1.5)
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.rateCapped))
    }

    func test_reachingTheGoalSwitchesToMaintenance() {
        var i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 2300 }), currentKcal: 2300, goalKg: 95)
        i.goalKg = i.weightKg + 1
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.goalReached))
        XCTAssertGreaterThan(p.deltaKcal, 0)
    }

    func test_aggressiveCutIsNeverAdjustedWhileActive() {
        var i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 1500 }), currentKcal: 1500, bmr: floor1900BMR, aggressive: .active(day: 3))
        i.macroSettings = MacroSettings()
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.action, .keep)
        XCTAssertEqual(p.newKcal, 1500)
        XCTAssertTrue(p.flags.contains(.aggressiveActive))
        XCTAssertTrue(p.headline.contains("day 3 of 7"))
        XCTAssertEqual(p.macros.protein, (2.2 * i.weightKg).rounded(), "protein stays at the normal g/kg")
    }

    func test_expiredAggressiveCutRecommendsTheFloorOrADietBreak() throws {
        let i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 1500 }), currentKcal: 1500, bmr: floor1900BMR, aggressive: .expired(day: 9))
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.action, .returnToFloor)
        XCTAssertEqual(p.newKcal, 1900)
        XCTAssertTrue(p.flags.contains(.aggressiveExpired))
        XCTAssertEqual(p.dietBreakDays, 3)
        // XCTUnwrap, not `!`: a nil here used to trap and take down the whole test run instead of failing this one test
        XCTAssertEqual(try XCTUnwrap(p.dietBreakKcal), 2800, accuracy: 120)          // maintenance
        XCTAssertTrue(p.reasons.joined().contains("past the 7-day limit"))
    }

    func test_aggressiveStaysAggressiveUntilYouChangeIt() {
        // even on day 20 the engine just recommends; it never returns .keep silently or extends
        let i = input(Sim(tdee: 2800, startKg: 90, length: 70, intake: { _ in 1500 }), currentKcal: 1500, bmr: floor1900BMR, aggressive: .expired(day: 20))
        XCTAssertEqual(CheckInEngine.propose(i).action, .returnToFloor)
    }

    /// Whatever the inputs, a normal (non-aggressive) check-in never goes under the floor and moves at most 150.
    func test_invariantsAcrossManyInputs() {
        var rng = SeededRNG(s: 2026)
        for _ in 0..<2000 {
            let w = Double.random(in: 50...130, using: &rng)
            let exp = Double.random(in: 1500...4000, using: &rng)
            let cur = (Double.random(in: 1300...3800, using: &rng) / 5).rounded() * 5
            let bmr = Bool.random(using: &rng) ? Double.random(in: 1300...2200, using: &rng) : nil
            let floor = StrategyLimits.coachFloor(bmr: bmr)
            let kind = [GoalKind.lose, .maintain, .gain].randomElement(using: &rng)!
            let i = CheckInInput(kind: kind, planRateKgPerWeek: Double.random(in: -1.5...1.0, using: &rng), goalKg: nil, weightKg: w,
                                 actualRateKgPerWeek: Double.random(in: -1.5...1.0, using: &rng), expenditure: exp,
                                 previousExpenditure: exp + Double.random(in: -120...120, using: &rng),
                                 confidence: [ConfidenceLevel.low, .medium, .high].randomElement(using: &rng)!, completeDays: Int.random(in: 10...28, using: &rng),
                                 weekCompleteDays: Int.random(in: 0...7, using: &rng), weekAvgIntake: cur, currentKcal: max(cur, floor), bmr: bmr)
            let p = CheckInEngine.propose(i)
            XCTAssertGreaterThanOrEqual(p.newKcal, floor, "floor")
            XCTAssertLessThanOrEqual(abs(p.deltaKcal), 150.0001, "step")
            XCTAssertGreaterThanOrEqual(p.newKcal, 900)
            if i.confidence == .low || i.completeDays < 21 { XCTAssertLessThanOrEqual(abs(p.deltaKcal), 75.0001, "thin data step") }
            XCTAssertFalse(p.headline.isEmpty)
            XCTAssertGreaterThanOrEqual(p.macros.carbs, 0)
        }
    }
}

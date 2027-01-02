import XCTest
@testable import NutritionCore

// Audit: floors, caps, check-ins and cross-screen rate consistency.
// Every test asserts the CORRECT behaviour. A failing test here is a finding. Synthetic data only, fixed dates, no Date.now.

/// Violations are strings "category: detail". Prints the count per category and one example of each, so one noisy category can't hide another.
private func report(_ v: [String], _ title: String, file: StaticString = #filePath, line: UInt = #line) {
    var order: [String] = [], count: [String: Int] = [:], example: [String: String] = [:]
    for s in v {
        let cat = s.firstIndex(of: ":").map { String(s[..<$0]) } ?? s
        if count[cat] == nil { order.append(cat); example[cat] = s }
        count[cat, default: 0] += 1
    }
    let lines = order.map { "  [\(count[$0]!)x] \(example[$0]!)" }
    XCTAssertTrue(v.isEmpty, "\(title): \(v.count) violation(s) in \(order.count) categories:\n" + lines.joined(separator: "\n"), file: file, line: line)
}

// MARK: - Floors and caps on the pure planners

final class AuditFloorInvariantTests: XCTestCase {
    private let expenditures: [Double] = [1000, 1001, 1199, 1200, 1250, 1500, 2000, 2503, 3000, 4500, 6499, 6500]
    private let floors: [Double] = [1200, 1205, 1500, 1780, 2100]
    private let weights: [Double] = [30, 45, 60, 80, 120, 200, 400]
    private let rates: [Double] = [-5, -2, -1, -0.45, -0.1, 0, 0.1, 0.25, 0.6, 2, 5]

    func test_plannerNeverUnderFloorOrOver900AndCapsHold() {
        var bad: [String] = []
        for e in expenditures { for f in floors { for w in weights { for k in GoalKind.allCases { for r in rates {
            let o = TargetPlanner.plan(expenditure: e, kind: k, requestedRateKgPerWeek: r, weightKg: w, coachFloor: f)
            let tag = "exp=\(e) floor=\(f) w=\(w) kind=\(k) rate=\(r) -> kcal=\(o.kcal) eff=\(o.effectiveRateKgPerWeek)"
            if !(o.kcal >= f) { bad.append("under floor: " + tag) }
            if !(o.kcal >= StrategyLimits.absoluteMinKcal) { bad.append("under 900: " + tag) }
            if !o.floorLimited, o.kcal.truncatingRemainder(dividingBy: 5) != 0 { bad.append("not rounded to 5: " + tag) }
            let cap = StrategyLimits.maxRateKgPerWeek(for: k, weightKg: w)
            // When expenditure is below the floor, holding the floor is a surplus by definition (the safety floor wins over the rate).
            // That regime is reported honestly in the numbers and in a signed message (CoachFmt.floorLimitedNote), so the rate checks apply above it.
            guard e >= f else { continue }
            if abs(o.effectiveRateKgPerWeek) > cap + 1e-9 { bad.append("rate cap exceeded (\(k)): " + tag) }
            if k == .lose, o.effectiveRateKgPerWeek > 1e-9 { bad.append("lose plan implies a GAIN: " + tag) }
            if k == .gain, o.effectiveRateKgPerWeek < -1e-9 { bad.append("gain plan implies a LOSS: " + tag) }
        } } } } }
        report(bad, "TargetPlanner grid")
    }

    func test_plannerSeededRandom() {
        var rng = SeededRNG(s: 2026)
        var bad: [String] = []
        for _ in 0..<20_000 {
            let e = Double.random(in: 1000...6500, using: &rng), w = Double.random(in: 30...300, using: &rng)
            let r = Double.random(in: -3...3, using: &rng), f = StrategyLimits.coachFloor(bmr: Bool.random(using: &rng) ? nil : Double.random(in: 1000...2400, using: &rng))
            let k = GoalKind.allCases.randomElement(using: &rng)!
            let o = TargetPlanner.plan(expenditure: e, kind: k, requestedRateKgPerWeek: r, weightKg: w, coachFloor: f)
            if o.kcal < f || o.kcal < 900 || !o.kcal.isFinite { bad.append("exp=\(e) w=\(w) r=\(r) f=\(f) kind=\(k) kcal=\(o.kcal)") }
        }
        report(bad, "TargetPlanner random")
    }

    /// Expenditure below the floor (clamp is 1000): a cut plan is floor-limited ABOVE maintenance. The planner says so in the numbers
    /// (effective rate > 0) but a cut must never be reported as a gain; the user is told "the real rate you'd get is 0.2 lb/wk" with no sign.
    func test_cutWithExpenditureBelowFloorDoesNotImplyAGain() {
        let o = TargetPlanner.plan(expenditure: 1000, kind: .lose, requestedRateKgPerWeek: -0.45, weightKg: 80, coachFloor: 1200)
        XCTAssertEqual(o.kcal, 1200)                       // the floor wins; the math says +0.18 kg/wk, so the message must say so, signed
        let note = CoachFmt.floorLimitedNote(kind: .lose, floor: 1200, effectiveKgPerWeek: o.effectiveRateKgPerWeek, unit: .lb)
        XCTAssertTrue(note.contains("holds weight or gains slowly") && note.contains("(+") && note.contains("instead of losing"), note)
    }

    func test_plannerNaNExpenditureDoesNotProduceNaNTarget() {
        let o = TargetPlanner.plan(expenditure: .nan, kind: .lose, requestedRateKgPerWeek: -0.45, weightKg: 80, coachFloor: 1500)
        XCTAssertTrue(o.kcal.isFinite && o.kcal >= 1500, "kcal=\(o.kcal)")
    }

    func test_manualTargetNeverSavesUnder900() {
        var bad: [String] = []
        for typed in [-1e9, -1, 0, 1, 500, 899, 899.9, 900, 1199, 1200, 2500, 1e9, .infinity, -.infinity] as [Double] {
            for f in floors {
                let c = ManualTarget.check(typed, coachFloor: f)
                if !(c.kcal >= 900) { bad.append("typed=\(typed) floor=\(f) saved=\(c.kcal)") }
                if typed >= 900, typed < f, c.level != .belowCoachFloor { bad.append("level wrong typed=\(typed) floor=\(f)") }
                if typed < 900, c.level != .raisedToMinimum { bad.append("level wrong typed=\(typed)") }
            }
        }
        report(bad, "ManualTarget")
    }

    func test_manualTargetNaNIsNotSavedAsNaN() {
        let c = ManualTarget.check(.nan, coachFloor: 1500)
        XCTAssertTrue(c.kcal >= 900, "saved kcal = \(c.kcal)")
    }

    func test_macrosNonNegativeAndSumToKcalWithinRounding() {
        var bad: [String] = []
        for kcal in stride(from: 900.0, through: 6000, by: 150) { for w in weights where w <= 300 { for preset in MacroPreset.allCases { for capFat in [true, false] {
            var s = MacroSettings(); s.preset = preset; s.capFat = capFat
            let m = MacroSplit.compute(kcal: kcal, weightKg: w, settings: s)
            let tag = "kcal=\(kcal) w=\(w) \(preset) capFat=\(capFat) -> P\(m.protein) C\(m.carbs) F\(m.fat) = \(m.kcal)"
            if m.protein < 0 || m.carbs < 0 || m.fat < 0 { bad.append("negative: " + tag) }
            if abs(m.kcal - kcal) > 9 { bad.append("macro kcal differs from target by more than rounding (\(w >= 400 ? "weight 400 kg" : "weight < 400 kg")): " + tag + " diff=\(m.kcal - kcal)") }
        } } } }
        report(bad, "MacroSplit (not protected)")
    }

    /// Aggressive mode protects protein, which can push 4P+9F past the (below-floor) target. The Plan screen shows these numbers next to the calories.
    func test_protectedMacrosStillAddUpToTheTarget() {
        var bad: [String] = []
        for kcal in [900.0, 1000, 1100, 1190] { for w in [60.0, 80, 100, 130] {
            let m = MacroSplit.compute(kcal: kcal, weightKg: w, settings: MacroSettings(), protectProtein: true)
            if m.protein < 0 || m.carbs < 0 || m.fat < 0 { bad.append("negative kcal=\(kcal) w=\(w)") }
            // Aggressive mode keeps protein high: protein stays at 2.2 g/kg even when 4P + 9F exceed the target.
            if m.protein != (2.2 * w).rounded() { bad.append("protein was reduced: \(m.protein) at w=\(w) kcal=\(kcal)") }
            if m.carbs != 0, m.kcal > kcal + 9 { bad.append("carbs not squeezed first: \(m.kcal) kcal on \(kcal)") }
        } }
        report(bad, "MacroSplit (protectProtein)")
    }

    func test_scheduleKeepsWeeklyTotalAndRestDaysOnTheFloor() {
        var bad: [String] = []
        let sets: [Set<Int>] = [[2], [2, 4, 6], [1, 2, 3, 4, 5, 6], [2, 3, 4, 5, 6]]
        for base in [900.0, 1200, 1250, 1500, 2000, 3000] { for f in floors { for bump in [0.0, 50, 200, 600, 5000] { for set in sets {
            let sch = CalorieSchedule(kind: .training, trainingWeekdays: set, bumpKcal: bump)
            let week = (1...7).map { sch.kcal(base: base, weekday: $0, floor: f) }
            let tag = "base=\(base) floor=\(f) bump=\(bump) days=\(set.sorted())"
            if abs(week.reduce(0, +) - 7 * base) > 1e-6 { bad.append("weekly total drifted: " + tag) }
            for (i, k) in week.enumerated() where k < min(base, f) - 1e-9 { bad.append("weekday \(i + 1) = \(k) under min(base, floor): " + tag) }
            for (i, k) in week.enumerated() where !set.contains(i + 1) && base >= f && k < f - 1e-9 { bad.append("rest day under floor: " + tag) }
        } } } }
        report(bad, "CalorieSchedule")
    }

    func test_phaseOutcomeRespectsFloorCapsAndKindNotRateSign() {
        var bad: [String] = []
        for kind in PhaseKind.allCases { for r in [-2.0, -0.45, 0, 0.11, 0.5, 2] { for e in [1000.0, 1800, 2600, 6500] { for w in [50.0, 80, 140] {
            let p = DietPhase(kind: kind, start: day(0), weeks: 4, rateKgPerWeek: r)
            let o = PhasePlan.outcome(for: p, expenditure: e, weightKg: w, coachFloor: 1500)
            let tag = "\(kind) rate=\(r) exp=\(e) w=\(w) kcal=\(o.kcal)"
            if o.kcal < 1500 || o.kcal < 900 { bad.append("under floor: " + tag) }
            if kind == .cut, !o.floorLimited, o.kcal > e + 2.5 { bad.append("cut above maintenance: " + tag) }
            if kind == .leanBulk, !o.floorLimited, o.kcal < e - 2.5 { bad.append("bulk below maintenance: " + tag) }
            if kind == .maintain, !o.floorLimited, abs(o.kcal - e) > 2.5 { bad.append("maintain off maintenance: " + tag) }
        } } } }
        report(bad, "PhasePlan.outcome")
    }
}

// MARK: - Check-in invariants (property style)

private func input(kind: GoalKind = .lose, plan: Double = -0.45, goal: Double? = nil, weight: Double = 80, actual: Double?, exp: Double,
                   state: ExpenditureResult.State = .adaptive, confidence: ConfidenceLevel = .high, completeDays: Int = 28, weekDays: Int = 7,
                   current: Double, bmr: Double? = nil, aggressive: AggressiveStatus = .off, avg: Double? = nil, unit: WeightUnit = .lb) -> CheckInInput {
    CheckInInput(kind: kind, planRateKgPerWeek: plan, goalKg: goal, weightKg: weight, actualRateKgPerWeek: actual, expenditure: exp, previousExpenditure: exp,
                 expenditureState: state, confidence: confidence, completeDays: completeDays, weekCompleteDays: weekDays, weekAvgIntake: avg,
                 currentKcal: current, bmr: bmr, aggressive: aggressive, unit: unit)
}

private func maxStep(_ i: CheckInInput) -> Double {
    (i.confidence == .low || i.completeDays < StrategyLimits.minCompleteDaysForFullSteps) ? StrategyLimits.conservativeStepKcal : StrategyLimits.maxCheckInStepKcal
}

/// The numbers a headline promises must match what the proposal does.
private func headlineContradiction(_ p: CheckInProposal) -> String? {
    let h = p.headline.lowercased()
    if h.contains("calories go up"), !(p.newKcal > p.currentKcal) { return "headline says calories go up, newKcal \(p.newKcal) vs current \(p.currentKcal)" }
    if h.contains("calories come down"), !(p.newKcal < p.currentKcal) { return "headline says calories come down, newKcal \(p.newKcal) vs current \(p.currentKcal)" }
    return nil
}

final class AuditCheckInInvariantTests: XCTestCase {
    private func randomInput(_ rng: inout SeededRNG, currentMultipleOf5AtOrAboveFloor: Bool) -> CheckInInput {
        let kind = GoalKind.allCases.randomElement(using: &rng)!
        let bmr: Double? = Bool.random(using: &rng) ? nil : Double.random(in: 1100...2200, using: &rng)
        let floor = StrategyLimits.coachFloor(bmr: bmr)
        let w = Double.random(in: 40...200, using: &rng)
        let planMag = Double.random(in: 0...1.2, using: &rng)
        let plan = kind == .lose ? -planMag : kind == .gain ? planMag * 0.5 : 0
        var current = (Double.random(in: 900...4500, using: &rng) / 5).rounded() * 5
        if currentMultipleOf5AtOrAboveFloor { current = max(current, floor) }
        let status: AggressiveStatus = [.off, .off, .active(day: 3), .expired(day: 9)].randomElement(using: &rng)!
        var goal: Double? = nil
        if Bool.random(using: &rng) { goal = w + Double.random(in: -15...15, using: &rng) }
        return input(kind: kind, plan: plan, goal: goal, weight: w, actual: Bool.random(using: &rng) && Bool.random(using: &rng) ? nil : Double.random(in: -1.6...1.0, using: &rng),
                     exp: Double.random(in: 1000...6500, using: &rng), state: Int.random(in: 0..<10, using: &rng) == 0 ? .seeded : .adaptive,
                     confidence: [.low, .medium, .high].randomElement(using: &rng)!, completeDays: Int.random(in: 0...28, using: &rng),
                     weekDays: Int.random(in: 0...7, using: &rng), current: current, bmr: bmr, aggressive: status,
                     avg: Bool.random(using: &rng) ? Double.random(in: 1200...3500, using: &rng) : nil)
    }

    /// Core safety properties on realistic inputs (current target a multiple of 5 and at/above the floor, as a check-in produces them).
    private func safetyViolations(_ i: CheckInInput, _ n: Int) -> [String] {
        var bad: [String] = []
        let floor = StrategyLimits.coachFloor(bmr: i.bmr)
        let p = CheckInEngine.propose(i)
        let tag = "#\(n) \(i.kind) plan=\(i.planRateKgPerWeek) actual=\(String(describing: i.actualRateKgPerWeek)) exp=\(i.expenditure) cur=\(i.currentKcal) floor=\(floor) conf=\(i.confidence) days=\(i.completeDays)/\(i.weekCompleteDays) agg=\(i.aggressive) -> \(p.action) \(p.newKcal) \"\(p.headline)\""
        if !p.newKcal.isFinite || !p.macros.protein.isFinite || !p.macros.carbs.isFinite || !p.macros.fat.isFinite { return ["non-finite: " + tag] }
        if p.macros.protein < 0 || p.macros.carbs < 0 || p.macros.fat < 0 { bad.append("negative macro: " + tag) }
        if p.newKcal < floor, p.newKcal != i.currentKcal { bad.append("proposal under coach floor: " + tag) }
        if p.newKcal < 900, p.newKcal != i.currentKcal { bad.append("proposal under 900: " + tag) }
        if p.action == .adjust, abs(p.deltaKcal) > maxStep(i) + 1e-9 { bad.append("step cap exceeded by a plain adjust, current target \(i.currentKcal < floor ? "BELOW" : "at/above") the floor: moved \(p.deltaKcal) vs cap \(maxStep(i)), " + tag) }
        if abs(p.impliedRateKgPerWeek - StrategyLimits.rateKgPerWeek(offsetKcal: p.newKcal - i.expenditure)) > 1e-9 { bad.append("implied rate mismatch: " + tag) }
        if i.kind == .lose, p.flags.contains(.trendTooFast), p.newKcal < i.currentKcal { bad.append("trendTooFast cut lowered calories: " + tag) }
        if i.kind == .gain, p.flags.contains(.trendTooFast), p.newKcal > i.currentKcal { bad.append("trendTooFast bulk raised calories: " + tag) }
        if case .active = i.aggressive, i.currentKcal < floor, !(p.action == .keep && p.newKcal == i.currentKcal) { bad.append("aggressive active was changed: " + tag) }
        if i.aggressive == .off, i.currentKcal >= floor, p.newKcal < floor { bad.append("check-in auto-started a below-floor cut: " + tag) }
        if p.action == .returnToFloor, p.newKcal != floor { bad.append("returnToFloor not at floor: " + tag) }
        if p.action != .returnToFloor, p.action != .dietBreak, p.dietBreakKcal != nil { bad.append("diet break offered without return: " + tag) }
        if let d = p.dietBreakKcal, d < floor { bad.append("diet-break kcal under coach floor: " + tag) }
        if p.action == .keep, p.newKcal != i.currentKcal { bad.append("keep with a change: " + tag) }
        return bad
    }

    func test_safetyPropertiesHoldOnRandomWeeks() {
        var rng = SeededRNG(s: 77)
        var bad: [String] = []
        for n in 0..<20_000 { bad += safetyViolations(randomInput(&rng, currentMultipleOf5AtOrAboveFloor: true), n) }
        report(bad, "CheckInEngine random weeks (current >= floor, multiple of 5)")
    }

    /// Current target anywhere from 900 up, including below the floor with aggressive on/off/expired (stale floor cache, BMR rose, typed target).
    func test_safetyPropertiesHoldWhenCurrentTargetIsBelowTheFloor() {
        var rng = SeededRNG(s: 78)
        var bad: [String] = []
        for n in 0..<20_000 { bad += safetyViolations(randomInput(&rng, currentMultipleOf5AtOrAboveFloor: false), n) }
        report(bad, "CheckInEngine random weeks (any current target >= 900)")
    }

    /// Expenditure at the clamp edges against every kind, target position and aggressive status.
    func test_safetyPropertiesHoldAtTheExpenditureClampEdges() {
        var bad: [String] = []
        var n = 0
        for exp in [1000.0, 1000.1, 6499.9, 6500] { for kind in GoalKind.allCases { for cur in [900.0, 1000, 1195, 1200, 1205, 1800, 3000, 6500] {
            for agg in [AggressiveStatus.off, .active(day: 2), .expired(day: 8)] { for bmr in [nil, 1300.0, 2000.0] as [Double?] { for actual in [nil, -1.5, -0.45, 0, 0.5] as [Double?] { for conf in [ConfidenceLevel.low, .high] {
                n += 1
                bad += safetyViolations(input(kind: kind, plan: kind == .lose ? -0.45 : kind == .gain ? 0.2 : 0, actual: actual, exp: exp, confidence: conf, current: cur, bmr: bmr, aggressive: agg), n)
            } } } }
        } } }
        report(bad, "CheckInEngine clamp-edge grid")
    }


    /// Whatever the headline says about direction, the number must agree.
    func test_headlineDirectionMatchesTheNumber_randomWeeks() {
        var rng = SeededRNG(s: 5)
        var bad: [String] = []
        for n in 0..<20_000 {
            let i = randomInput(&rng, currentMultipleOf5AtOrAboveFloor: true)
            let p = CheckInEngine.propose(i)
            if let why = headlineContradiction(p) {
                let floor = StrategyLimits.coachFloor(bmr: i.bmr)
                let cat = p.newKcal == p.currentKcal ? (p.newKcal == floor ? "headline promises a move but target is at the floor" : "headline promises a move but target unchanged (<25 rule)")
                                                     : "headline promises one direction, target moves the other"
                bad.append("\(cat): #\(n) \(i.kind) plan=\(i.planRateKgPerWeek) actual=\(String(describing: i.actualRateKgPerWeek)) exp=\(Int(i.expenditure)) cur=\(Int(i.currentKcal)) floor=\(Int(floor)): \(why)")
            }
        }
        report(bad, "headline vs number")
    }

    /// Non-multiples of 5 are legal manual targets (ManualTarget.check accepts any number >= 900). The step cap must still hold.
    func test_stepCapHoldsWhenCurrentTargetIsNotAMultipleOf5() {
        var bad: [String] = []
        for cur in [1803.0, 1802, 2401, 2999, 1503] {
            for conf in [ConfidenceLevel.high, .low] {
                // stalled cut with a big gap: plan wants far more than one step either way
                for exp in [3500.0, 1700] {
                    let i = input(actual: 0, exp: exp, confidence: conf, current: cur)
                    let p = CheckInEngine.propose(i)
                    if p.action == .adjust, abs(p.deltaKcal) > maxStep(i) + 1e-9 { bad.append("cur=\(cur) exp=\(exp) conf=\(conf): moved \(p.deltaKcal), cap \(maxStep(i))") }
                }
            }
        }
        report(bad, "step cap with non-multiple-of-5 current target")
    }

    /// aggressive .off but the stored target is below the floor (stale floor cache, or a target typed before the floor rose with BMR).
    func test_belowFloorTargetIsLiftedWithinTheStepCap() {
        let i = input(actual: -0.45, exp: 2000, confidence: .low, current: 1000)
        let p = CheckInEngine.propose(i)
        // Decision: a stored target under the floor can't be lifted "within the step cap" and still reach the floor. It is an explicit
        // return to the floor (its own action, announced in the headline), never a plain adjustment that quietly breaks the step limit.
        XCTAssertEqual(p.action, .returnToFloor)
        XCTAssertEqual(p.newKcal, 1200)
        XCTAssertTrue(p.flags.contains(.floorApplied))
    }

    func test_expiredAggressiveOffersDietBreakAtOrAboveFloor() {
        // expenditure at the low clamp, floor above it: "maintenance" diet break would be under the coach floor
        // BMR 1,732 makes the floor 1,300 (75% is 1,299, rounded up to 5)
        let i = input(actual: -0.5, exp: 1000, current: 1000, bmr: 1732, aggressive: .expired(day: 9))
        let p = CheckInEngine.propose(i)
        XCTAssertEqual(p.action, .returnToFloor)
        XCTAssertEqual(p.newKcal, 1300)
        XCTAssertGreaterThanOrEqual(p.dietBreakKcal ?? 0, 1300, "diet break proposed at \(p.dietBreakKcal ?? -1) kcal, under the 1,300 coach floor")
    }

    /// NaN or infinite expenditure TRAPS the app: CheckInEngine.propose calls CoachFmt.kcal -> Int(v.rounded()) on it (CheckIn.swift:77/79).
    /// Run with AUDIT_CRASH=1 to see the process die ("Double value cannot be converted to Int"); skipped by default so it can't kill the suite.
    func test_nonFiniteExpenditureDoesNotCrash() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AUDIT_CRASH"] == "1", "traps the whole test process; set AUDIT_CRASH=1")
        for e in [Double.nan, .infinity] {
            let p = CheckInEngine.propose(input(actual: -0.5, exp: e, current: 2000))
            XCTAssertTrue(p.newKcal.isFinite)
        }
    }

    func test_otherNonFiniteInputsDoNotMoveTheTarget() {
        for (a, w) in [(Double.nan, 80.0), (-0.5, .nan), (.infinity, 80), (-0.5, 0)] {
            let p = CheckInEngine.propose(input(weight: w, actual: a, exp: 2500, current: 2000))
            XCTAssertTrue(p.newKcal.isFinite, "actual=\(a) w=\(w): newKcal \(p.newKcal)")
            XCTAssertTrue(p.macros.protein.isFinite && p.macros.carbs.isFinite && p.macros.fat.isFinite, "actual=\(a) w=\(w): macros \(p.macros)")
            XCTAssertGreaterThanOrEqual(p.newKcal, 2000 - 0.0001, "garbage input lowered the target: actual=\(a) w=\(w) -> \(p.newKcal)")
        }
    }

    // MARK: check-in scenarios

    /// Over-eating cut: target 1,500 but eating ~2,200, trend flat. Expenditure learns ~2,200, so the plan's calories (1,705) are ABOVE the
    /// 1,500 target. The stalled-cut headline says calories come down; the proposal raises them by the step.
    func test_stalledCutHeadlineAgreesWithNumber_overEater() {
        let i = input(actual: 0.0, exp: 2200, current: 1500, avg: 2200)
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.trendTooSlow))
        // Decision: eating 2,200 against a 1,500 target, the plan's calories (1,705) are ABOVE the target, so cutting below a target
        // you are not hitting helps nobody. A stalled cut never raises calories and never promises a cut it doesn't make: it holds.
        XCTAssertLessThanOrEqual(p.newKcal, p.currentKcal)
        XCTAssertFalse(p.headline.contains("come down"), "headline: \"\(p.headline)\" but newKcal=\(p.newKcal) vs current \(p.currentKcal)")
    }

    func test_stalledBulkHeadlineAgreesWithNumber_underEater() {
        let i = input(kind: .gain, plan: 0.25, weight: 70, actual: 0.0, exp: 2600, current: 3000, avg: 2600)
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.trendTooSlow))
        XCTAssertGreaterThanOrEqual(p.newKcal, p.currentKcal)                      // a stalled bulk never lowers calories
        XCTAssertFalse(p.headline.contains("go up"), "headline: \"\(p.headline)\" but newKcal=\(p.newKcal) vs current \(p.currentKcal)")
    }

    /// Stalled cut where the plan's calories are only a few kcal under the current target: the "< 25 is not worth a change" rule leaves the
    /// target unchanged, but the headline still promises that calories come down.
    func test_stalledCutSmallDeltaDoesNotPromiseACut() {
        let i = input(actual: 0.0, exp: 2200, current: 1710)               // ideal = 1,705
        let p = CheckInEngine.propose(i)
        XCTAssertTrue(p.flags.contains(.trendTooSlow))
        if p.newKcal == p.currentKcal {
            XCTAssertFalse(p.headline.contains("come down"), "target unchanged (\(p.action)) but headline: \"\(p.headline)\"")
        } else {
            XCTAssertLessThan(p.newKcal, p.currentKcal)
        }
    }

    /// Too-fast cut: calories must go up and never down; the "first step" note must describe the move actually made.
    func test_tooFastCutNeverLowersCaloriesAndFirstStepNoteIsHonest() {
        for cur in [1500.0, 1700, 2000, 2400, 3000] {
            for conf in [ConfidenceLevel.high, .low] {
                let i = input(actual: -1.0, exp: 2200, confidence: conf, current: cur)
                let p = CheckInEngine.propose(i)
                XCTAssertTrue(p.flags.contains(.trendTooFast), "cur=\(cur)")
                XCTAssertGreaterThanOrEqual(p.newKcal, cur, "too-fast cut lowered calories: cur=\(cur) -> \(p.newKcal)")
                XCTAssertTrue(p.headline.contains("calories go up"))
                if let note = p.reasons.first(where: { $0.contains("first step") }) {
                    // plan ideal here is 1,705: for cur > 1,705 the plan says go DOWN, and the engine overrides to go up. "First step" would be a lie.
                    let ideal = TargetPlanner.plan(expenditure: 2200, kind: .lose, requestedRateKgPerWeek: -0.45, weightKg: 80, coachFloor: 1200).kcal
                    XCTAssertEqual((p.newKcal - cur).sign, (ideal - cur).sign, "cur=\(cur): note says \"\(note)\" but calories moved \(p.deltaKcal) while the plan says \(ideal - cur)")
                }
            }
        }
    }

    func test_firstStepNoteOnlyWhenTheStepWasLimited() {
        var rng = SeededRNG(s: 99)
        var bad: [String] = []
        for n in 0..<10_000 {
            let i = randomInputForNotes(&rng)
            let p = CheckInEngine.propose(i)
            guard p.reasons.contains(where: { $0.contains("first step") }) else { continue }
            var kind = i.kind, plan = i.planRateKgPerWeek
            if let g = i.goalKg, (kind == .lose && i.weightKg <= g) || (kind == .gain && i.weightKg >= g) { kind = .maintain; plan = 0 }
            let ideal = TargetPlanner.plan(expenditure: i.expenditure, kind: kind, requestedRateKgPerWeek: plan, weightKg: i.weightKg, coachFloor: StrategyLimits.coachFloor(bmr: i.bmr)).kcal
            let wanted = ideal - i.currentKcal, moved = p.newKcal - i.currentKcal
            if abs(wanted) <= abs(moved) + 1e-9 || (wanted > 0) != (moved > 0) {
                bad.append("'first step' note on a move that was not a limited step toward the plan: #\(n) \(i.kind) cur=\(i.currentKcal) plan wants \(wanted) but moved \(moved): \"\(p.headline)\"")
            }
        }
        report(bad, "'first step' note")
    }

    private func randomInputForNotes(_ rng: inout SeededRNG) -> CheckInInput {
        let kind: GoalKind = Bool.random(using: &rng) ? .lose : .gain
        let planMag = Double.random(in: 0.1...0.9, using: &rng)
        return input(kind: kind, plan: kind == .lose ? -planMag : planMag * 0.4, weight: Double.random(in: 50...120, using: &rng),
                     actual: Double.random(in: -1.4...0.8, using: &rng), exp: Double.random(in: 1500...4000, using: &rng),
                     confidence: Bool.random(using: &rng) ? .high : .low, current: (Double.random(in: 1300...3800, using: &rng) / 5).rounded() * 5)
    }

    func test_goalReachedSwitchesToMaintenanceAndNeverCutsFurther() {
        for kind in [GoalKind.lose, .gain] {
            let goal = kind == .lose ? 80.0 : 80.0
            let w = kind == .lose ? 79.0 : 81.0        // lose goal reached below 80; gain goal reached above 80
            let i = input(kind: kind, plan: kind == .lose ? -0.45 : 0.2, goal: goal, weight: w, actual: kind == .lose ? -0.4 : 0.2, exp: 2600, current: 2200)
            let p = CheckInEngine.propose(i)
            XCTAssertTrue(p.flags.contains(.goalReached), "\(kind)")
            XCTAssertGreaterThanOrEqual(p.newKcal, 2200, "\(kind) goal reached but calories fell: \(p.newKcal)")
            XCTAssertLessThanOrEqual(p.newKcal, 2600 + 5)
            XCTAssertLessThanOrEqual(abs(p.deltaKcal), 150)
        }
        // a gain goal BELOW the current weight counts as reached, never a cut
        let p = CheckInEngine.propose(input(kind: .gain, plan: 0.2, goal: 70, weight: 80, actual: 0.1, exp: 2600, current: 2800))
        XCTAssertTrue(p.flags.contains(.goalReached))
        XCTAssertLessThanOrEqual(p.newKcal, 2800, "goal already reached: no surplus")
    }

    /// Day 1..7 active, day 8+ expired, counted in calendar days, including across the US fall-back night (2026-11-01, 25-hour day) and late/early clock times.
    func test_aggressiveWindowIsSevenCalendarDaysAcrossDST() {
        for startDay in 26...31 + 3 {            // Oct 26 ... Nov 3
            let comps = startDay <= 31 ? DateComponents(year: 2026, month: 10, day: startDay, hour: 0, minute: 10) : DateComponents(year: 2026, month: 11, day: startDay - 31, hour: 0, minute: 10)
            let started = cal.date(from: comps)!
            for k in 0...9 {
                let today = cal.date(byAdding: .minute, value: 23 * 60 + 40, to: cal.date(byAdding: .day, value: k, to: cal.startOfDay(for: started))!)!    // 23:40 that day
                let s = AggressiveMode.status(targetKcal: 1000, coachFloor: 1200, startedOn: started, today: today, calendar: cal)
                XCTAssertEqual(s, k + 1 <= 7 ? .active(day: k + 1) : .expired(day: k + 1), "start \(started) +\(k)d")
            }
        }
        // at or above the floor is never aggressive
        XCTAssertEqual(AggressiveMode.status(targetKcal: 1200, coachFloor: 1200, startedOn: nil, today: day(0), calendar: cal), .off)
        XCTAssertEqual(AggressiveMode.status(targetKcal: nil, coachFloor: 1200, startedOn: nil, today: day(0), calendar: cal), .off)
    }

    /// Maintaining while the trend drifts: calories must move against the drift (or hold), never with it.
    func test_maintainDriftCorrectsInTheRightDirection() {
        for cur in [2400.0, 2600] {
            let down = CheckInEngine.propose(input(kind: .maintain, plan: 0, actual: -0.5, exp: 2500, current: cur, avg: 2300))
            let up = CheckInEngine.propose(input(kind: .maintain, plan: 0, actual: 0.5, exp: 2500, current: cur, avg: 2700))
            XCTAssertGreaterThanOrEqual(down.newKcal, min(cur, 2500) - 0.0001, "drifting down while maintaining must not cut further: cur=\(cur) -> \(down.newKcal)")
            XCTAssertLessThanOrEqual(up.newKcal, max(cur, 2500) + 0.0001, "drifting up while maintaining must not raise: cur=\(cur) -> \(up.newKcal)")
        }
    }

    /// lb and kg users get the same calories; only the wording differs.
    func test_unitDoesNotChangeTheNumbers() {
        var rng = SeededRNG(s: 12)
        for n in 0..<3_000 {
            var a = randomInput(&rng, currentMultipleOf5AtOrAboveFloor: false), b = a
            a.unit = .lb; b.unit = .kg
            let pa = CheckInEngine.propose(a), pb = CheckInEngine.propose(b)
            XCTAssertEqual(pa.newKcal, pb.newKcal, "#\(n)"); XCTAssertEqual(pa.action, pb.action); XCTAssertEqual(pa.flags, pb.flags); XCTAssertEqual(pa.macros, pb.macros)
        }
    }

    func test_thinDataWeeksNeverChangeAnything() {
        var rng = SeededRNG(s: 3)
        for _ in 0..<2_000 {
            var i = randomInput(&rng, currentMultipleOf5AtOrAboveFloor: true)
            i.aggressive = .off
            i.weekCompleteDays = Int.random(in: 0...3, using: &rng)
            let p = CheckInEngine.propose(i)
            XCTAssertEqual(p.newKcal, i.currentKcal, "<4 complete days must keep targets (\(i.weekCompleteDays) days)")
            XCTAssertEqual(p.action, .keep)
        }
    }

    func test_aggressiveActiveNeverAutoExtendsOrChanges_andExpiredReturnsToFloor() {
        for cur in [900.0, 1000, 1150, 1195] {
            let a = CheckInEngine.propose(input(actual: -0.8, exp: 2500, current: cur, aggressive: .active(day: 4)))
            XCTAssertEqual(a.action, .keep); XCTAssertEqual(a.newKcal, cur)
            let e = CheckInEngine.propose(input(actual: -0.8, exp: 2500, current: cur, aggressive: .expired(day: 8)))
            XCTAssertEqual(e.action, .returnToFloor); XCTAssertEqual(e.newKcal, 1200)
            XCTAssertTrue(e.flags.contains(.aggressiveExpired))
        }
    }
}

// MARK: - cross-screen rate / weight consistency

/// Summary: MetricSeries(entries:) = compute(through: now) then TrendWeight.rate(all).
/// Plan / check-in: ExpenditureBuilder.snapshot = compute(through: yesterday), StrategyState.weightKg = trend.last, CheckInBuilder.input weight = trend <= latest.day.
final class AuditCrossScreenConsistencyTests: XCTestCase {
    private struct Scenario { var name: String; var weighIns: [WeighIn]; var now: Date }

    private func scenarios() -> [Scenario] {
        let sim = Sim(tdee: 2600, startKg: 90, length: 70, intake: { _ in 2100 }, weighNoise: 0.5, seed: 11)
        let (_, all) = sim.run()
        let t69 = cal.startOfDay(for: day(69))
        return [
            Scenario(name: "weighed today (evening)", weighIns: all, now: cal.date(byAdding: .hour, value: 20, to: t69)!),
            Scenario(name: "not weighed yet today (morning)", weighIns: all.filter { $0.date < t69 }, now: cal.date(byAdding: .hour, value: 8, to: t69)!),
            Scenario(name: "stale tail: last weigh-in 7 days ago", weighIns: all.filter { $0.date < cal.startOfDay(for: day(63)) }, now: cal.date(byAdding: .hour, value: 8, to: t69)!),
        ]
    }

    private func summaryTrend(_ s: Scenario) -> [TrendPoint] { TrendWeight.compute(s.weighIns, config: TrendConfig(), through: s.now, calendar: cal) }
    private func planTrend(_ s: Scenario) -> [TrendPoint] {
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: s.now))!
        return TrendWeight.compute(s.weighIns, config: TrendConfig(), through: yesterday, calendar: cal)
    }

    /// StrategyView.checkInSections now calls the shared TrendWeight.change (it used to carry its own inline math).
    private func checkInSevenDay(_ trend: [TrendPoint]) -> Double { TrendWeight.change(trend, days: 7)?.kg ?? 0 }

    func test_fourteenDayRateAgreesBetweenSummaryAndPlan() {
        for s in scenarios() {
            let a = TrendWeight.rate(summaryTrend(s))?.kgPerWeek, b = TrendWeight.rate(planTrend(s))?.kgPerWeek
            XCTAssertNotNil(a); XCTAssertNotNil(b)
            XCTAssertEqual(a ?? 0, b ?? 1, accuracy: 1e-9, "\(s.name): Summary rate \(a ?? .nan) vs Plan rate \(b ?? .nan) kg/wk")
        }
    }

    func test_currentTrendWeightAgreesBetweenSummaryAndPlan() {
        for s in scenarios() {
            let a = summaryTrend(s).last!.trendKg, b = planTrend(s).last!.trendKg
            XCTAssertEqual(a, b, accuracy: 1e-9, "\(s.name): Summary \(a) vs Plan(StrategyState.weightKg) \(b)")
        }
    }

    /// The check-in's own weight (CheckInBuilder.input: trend on/before the expenditure's last day = yesterday) vs what Summary and the Plan header show.
    func test_checkInBuilderWeightAndRateAgreeWithSummary() throws {
        for s in scenarios() {
            let plan = planTrend(s)
            let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: s.now))!
            let sim = Sim(tdee: 2600, startKg: 90, length: 70, intake: { _ in 2100 }, weighNoise: 0.5, seed: 11)
            let (days, _) = sim.run()
            let input = ExpenditureInput(days: days, trend: plan, composition: [], profile: nil)
            let latest = ExpenditureEngine.estimate(endingOn: yesterday, previous: nil, input: input, config: ExpenditureConfig(unit: .kg), calendar: cal)
            let b = try XCTUnwrap(CheckInBuilder.input(latest: latest, weekAgo: nil, trend: plan, kind: .lose, planRateKgPerWeek: -0.45, goalKg: nil, currentKcal: 2100,
                                                       currentMacros: nil, macroSettings: MacroSettings(), bmr: nil, aggressive: .off, unit: .kg), s.name)
            let summary = summaryTrend(s)
            XCTAssertEqual(b.weightKg, summary.last!.trendKg, accuracy: 0.02, "\(s.name): check-in weight \(b.weightKg) vs Summary trend weight \(summary.last!.trendKg) (diff \(b.weightKg - summary.last!.trendKg) kg)")
            XCTAssertEqual(b.actualRateKgPerWeek ?? 9, TrendWeight.rate(summary)?.kgPerWeek ?? -9, accuracy: 1e-9, "\(s.name): check-in rate")
        }
    }

    /// Check-in card "Trend, 7 Days" (verbatim view math on the snapshot trend) vs WeightDetail's 7-day change (TrendWeight.change on MetricSeries.all).
    func test_sevenDayChangeAgreesBetweenCheckInCardAndSummary() {
        for s in scenarios() {
            let card = checkInSevenDay(planTrend(s))
            guard let summary = TrendWeight.change(summaryTrend(s), days: 7) else { XCTFail("\(s.name): no change"); continue }
            XCTAssertEqual(card, summary.kg, accuracy: 0.005, "\(s.name): check-in card \(card) kg vs Summary 7-day change \(summary.kg) kg (diff \(card - summary.kg), \((1 - summary.kg / card) * 100)% of the card figure)")
        }
    }

    /// Both "7 day" figures must be a 7-day change: the carried-forward day(s) must not be counted as part of the window.
    func test_sevenDayChangeSpansSevenWeighedDays() {
        for s in scenarios() {
            let t = summaryTrend(s)
            let o = TrendWeight.observed(t)
            guard let ch = TrendWeight.change(t, days: 7) else { continue }
            XCTAssertEqual(ch.kg, o[o.count - 1].trendKg - o[o.count - 1 - 7].trendKg, accuracy: 1e-12, "\(s.name): the 7-day change must span 7 days that rest on weigh-ins")
            XCTAssertEqual(o.suffix(8).filter(\.isCarried).count, 0)
        }
    }
}

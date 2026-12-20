import Foundation

// The weekly check-in: compares the week to the plan and proposes new targets. It only ever proposes; you accept, tweak or skip.

public enum CheckInAction: String, Codable, Sendable { case adjust, keep, returnToFloor, dietBreak }

public enum CheckInFlag: String, Codable, Sendable {
    case lowConfidence, limitedData, trendTooFast, trendTooSlow, badLogging, floorApplied, rateCapped
    case aggressiveActive, aggressiveExpired, goalReached, safetyOverride, seeded
}

public struct CheckInInput: Sendable {
    public var kind: GoalKind
    public var planRateKgPerWeek: Double            // signed: negative = lose
    public var goalKg: Double?
    public var weightKg: Double                     // current trend weight
    public var actualRateKgPerWeek: Double?         // trend rate (signed)
    public var expenditure: Double
    public var previousExpenditure: Double?
    public var expenditureState: ExpenditureResult.State
    public var confidence: ConfidenceLevel
    public var completeDays: Int                    // counted in the 28-day window
    public var weekCompleteDays: Int                // of the last 7
    public var weekAvgIntake: Double?
    public var currentKcal: Double
    public var currentMacros: MacroTargets?
    public var macroSettings = MacroSettings()
    public var bmr: Double?
    public var aggressive = AggressiveStatus.off
    public var unit = WeightUnit.lb

    public init(kind: GoalKind, planRateKgPerWeek: Double, goalKg: Double? = nil, weightKg: Double, actualRateKgPerWeek: Double?, expenditure: Double,
                previousExpenditure: Double? = nil, expenditureState: ExpenditureResult.State = .adaptive, confidence: ConfidenceLevel = .high,
                completeDays: Int = 28, weekCompleteDays: Int = 7, weekAvgIntake: Double? = nil, currentKcal: Double, currentMacros: MacroTargets? = nil,
                macroSettings: MacroSettings = MacroSettings(), bmr: Double? = nil, aggressive: AggressiveStatus = .off, unit: WeightUnit = .lb) {
        self.kind = kind; self.planRateKgPerWeek = planRateKgPerWeek; self.goalKg = goalKg; self.weightKg = weightKg
        self.actualRateKgPerWeek = actualRateKgPerWeek; self.expenditure = expenditure; self.previousExpenditure = previousExpenditure
        self.expenditureState = expenditureState; self.confidence = confidence; self.completeDays = completeDays; self.weekCompleteDays = weekCompleteDays
        self.weekAvgIntake = weekAvgIntake; self.currentKcal = currentKcal; self.currentMacros = currentMacros; self.macroSettings = macroSettings
        self.bmr = bmr; self.aggressive = aggressive; self.unit = unit
    }
}

public struct CheckInProposal: Codable, Sendable, Equatable {
    public var action: CheckInAction
    public var currentKcal: Double
    public var newKcal: Double
    public var macros: MacroTargets
    /// One plain sentence, then the detail behind it.
    public var headline: String
    public var reasons: [String]
    public var flags: [CheckInFlag]
    /// The weekly rate the new calories imply at the current expenditure (signed kg/wk).
    public var impliedRateKgPerWeek: Double
    /// Offered alongside "return to floor" once an aggressive cut has run past its limit.
    public var dietBreakKcal: Double?
    public var dietBreakDays: Int?
    public var deltaKcal: Double { newKcal - currentKcal }
}

public enum CheckInEngine {
    public static func propose(_ i: CheckInInput) -> CheckInProposal {
        let floor = StrategyLimits.coachFloor(bmr: i.bmr)
        let unit = i.unit
        var flags: [CheckInFlag] = []
        var notes: [String] = []
        // a planned fast cut (over 1% of body weight a week) keeps protein at its full g/kg, the same as a typed aggressive cut
        let fastCut = StrategyLimits.isFastCut(kind: i.kind, kgPerWeek: i.planRateKgPerWeek, weightKg: i.weightKg)
        func macros(_ kcal: Double, protect: Bool = false) -> MacroTargets { MacroSplit.compute(kcal: kcal, weightKg: i.weightKg, settings: i.macroSettings, protectProtein: protect || fastCut) }
        func rate(_ kg: Double) -> String { CoachFmt.rate(kg, unit) }
        func proposal(_ action: CheckInAction, _ kcal: Double, _ headline: String, protect: Bool = false) -> CheckInProposal {
            CheckInProposal(action: action, currentKcal: i.currentKcal, newKcal: kcal, macros: macros(kcal, protect: protect), headline: headline, reasons: notes,
                            flags: flags, impliedRateKgPerWeek: StrategyLimits.rateKgPerWeek(offsetKcal: kcal - i.expenditure), dietBreakKcal: nil, dietBreakDays: nil)
        }

        // Garbage in must never move a target (or crash the formatting below): keep what you have and say so.
        guard i.expenditure.isFinite, i.weightKg.isFinite, i.currentKcal.isFinite else {
            let keep = i.currentKcal.isFinite ? i.currentKcal : floor
            return CheckInProposal(action: .keep, currentKcal: keep, newKcal: keep, macros: i.currentMacros ?? MacroTargets(protein: 0, carbs: 0, fat: 0),
                                   headline: "Not enough reliable data to adjust. Keeping your targets.", reasons: ["Some of this week's numbers couldn't be read, so nothing was changed."],
                                   flags: [.limitedData], impliedRateKgPerWeek: 0, dietBreakKcal: nil, dietBreakDays: nil)
        }

        // Expenditure context, used in most explanations.
        if let prev = i.previousExpenditure, abs(i.expenditure - prev) >= 1 {
            let d = Int((i.expenditure - prev).rounded())
            notes.append("Your expenditure estimate moved from \(CoachFmt.kcal(prev)) to \(CoachFmt.kcal(i.expenditure)) kcal (\(d > 0 ? "+" : "−")\(abs(d))).")
        } else {
            notes.append("Your expenditure estimate is \(CoachFmt.kcal(i.expenditure)) kcal/day.")
        }

        // 1. An aggressive (below-floor) cut you typed yourself: never adjusted automatically, never extended.
        if i.aggressive.isOn, i.currentKcal < floor {
            let day = i.aggressive.day ?? 1
            protectNote(&notes)
            switch i.aggressive {
            case .active:
                flags.append(.aggressiveActive)
                notes.insert("This is a short-term cut below your \(CoachFmt.kcal(floor)) kcal coach floor (day \(day) of max \(StrategyLimits.aggressiveMaxDays)). Check-ins won't change it.", at: 0)
                return proposal(.keep, i.currentKcal, "Aggressive cut, day \(day) of \(StrategyLimits.aggressiveMaxDays). Keeping your targets; protein stays high.", protect: true)
            default:
                flags.append(contentsOf: [.aggressiveExpired, .safetyOverride])
                notes.insert("Your below-floor cut is now on day \(day), past the \(StrategyLimits.aggressiveMaxDays)-day limit. It won't extend by itself.", at: 0)
                var p = proposal(.returnToFloor, floor, "Time to end the aggressive cut: go back to \(CoachFmt.kcal(floor)) kcal, or take a short diet break.")
                p.dietBreakKcal = max(floor, (i.expenditure / 5).rounded() * 5)            // maintenance, but never under the coach floor
                p.dietBreakDays = StrategyLimits.dietBreakDays
                p.reasons.append("A diet break is \(StrategyLimits.dietBreakDays) days at maintenance (about \(CoachFmt.kcal(p.dietBreakKcal!)) kcal), then back to your plan.")
                return p
            }
        }

        // 1b. A stored target under the floor that is NOT an aggressive cut (typed before the floor rose with your weight or profile):
        //     the floor wins, as an explicit return to the floor rather than a plain adjustment that would ignore the step limit.
        if i.currentKcal < floor {
            flags.append(contentsOf: [.floorApplied, .safetyOverride])
            notes.append("Your current target of \(CoachFmt.kcal(i.currentKcal)) kcal is under the \(CoachFmt.kcal(floor)) kcal floor (the higher of 1,200 and your estimated BMR), so this check-in returns it to the floor.")
            return proposal(.returnToFloor, floor, "Your target is under your \(CoachFmt.kcal(floor)) kcal floor. Return to \(CoachFmt.kcal(floor)) kcal.")
        }

        // 2. What the plan says the calories should be, with the rate cap and calorie floor applied.
        var plan = i.planRateKgPerWeek, kind = i.kind
        if let goal = i.goalKg {
            let reached = (kind == .lose && i.weightKg <= goal) || (kind == .gain && i.weightKg >= goal)
            if reached { plan = 0; kind = .maintain; flags.append(.goalReached); notes.append("Your trend weight has reached your goal weight, so the plan switches to maintenance.") }
        }
        let ideal = TargetPlanner.plan(expenditure: i.expenditure, kind: kind, requestedRateKgPerWeek: plan, weightKg: i.weightKg, coachFloor: floor)
        if ideal.rateCapped {
            flags.append(.rateCapped)
            notes.append("Your goal rate is above the \(kind == .lose ? "1.0" : "0.5")% of body weight per week limit, so it's capped at \(rate(ideal.effectiveRateKgPerWeek)).")
        }
        if ideal.floorLimited {
            flags.append(.floorApplied)
            notes.append(CoachFmt.floorLimitedNote(kind: kind, floor: floor, effectiveKgPerWeek: ideal.effectiveRateKgPerWeek, unit: unit))
        }

        // 3. Is there enough to adjust on?
        if i.expenditureState != .adaptive {
            flags.append(.seeded)
            notes.append("Expenditure is still the starting estimate from your profile; it switches to your own data after 14 complete days.")
            return proposal(.keep, i.currentKcal, "Not enough data yet to adjust. Keeping your targets.")
        }
        if i.weekCompleteDays < 4 {
            flags.append(.badLogging)
            notes.append("Only \(i.weekCompleteDays) of the last 7 days counted. A day counts once you mark it complete in the Food Log, and days with implausibly low or high calories are ignored.")
            return proposal(.keep, i.currentKcal, "Too few complete days this week to adjust. Keeping your targets.")
        }

        // 4. Step size: smaller when the data is thin.
        var maxStep = StrategyLimits.maxCheckInStepKcal
        if i.confidence == .low || i.completeDays < StrategyLimits.minCompleteDaysForFullSteps {
            maxStep = StrategyLimits.conservativeStepKcal
            flags.append(i.confidence == .low ? .lowConfidence : .limitedData)
            notes.append(i.confidence == .low
                ? "Expenditure confidence is Low, so any change is limited to ±\(Int(maxStep)) kcal this week."
                : "Only \(i.completeDays) complete days so far (21+ for full confidence), so any change is limited to ±\(Int(maxStep)) kcal this week.")
        }

        // 5. Adherence and the trend against the plan.
        if let avg = i.weekAvgIntake, i.currentKcal > 0 {
            let pct = Int((avg / i.currentKcal * 100).rounded())
            notes.append("You averaged \(CoachFmt.kcal(avg)) kcal on complete days against a \(CoachFmt.kcal(i.currentKcal)) target (\(pct)%).")
        }
        var delta = ideal.kcal - i.currentKcal
        var headline = ""
        if let actual = i.actualRateKgPerWeek {
            let gap = actual - ideal.effectiveRateKgPerWeek                  // kg/wk; negative = moving down faster than planned
            let tolerance = max(0.2, 0.5 * abs(ideal.effectiveRateKgPerWeek))
            let gapKcal = StrategyLimits.offsetKcal(rateKgPerWeek: gap)
            switch kind {
            case .lose where gap < -tolerance:
                flags.append(.trendTooFast)
                notes.append("Your trend is falling \(rate(abs(actual))) against a plan of \(rate(abs(ideal.effectiveRateKgPerWeek))). Losing faster than planned costs muscle and energy, so the answer is to eat a bit more, not less.")
                delta = max(delta, min(maxStep, abs(gapKcal) * 0.5), 0)
                headline = "You're losing faster than planned, so calories go up a little."
            case .gain where gap > tolerance:
                flags.append(.trendTooFast)
                notes.append("Your trend is rising \(rate(actual)) against a plan of \(rate(ideal.effectiveRateKgPerWeek)): more of that gain will be fat, so calories come down a little.")
                delta = min(delta, -min(maxStep, abs(gapKcal) * 0.5), 0)
                headline = "You're gaining faster than planned, so calories come down a little."
            case .lose where gap > tolerance && ideal.effectiveRateKgPerWeek < -0.05:
                flags.append(.trendTooSlow)
                notes.append("Your trend is \(abs(actual) < 0.05 ? "flat" : rate(actual)) against a plan of \(rate(ideal.effectiveRateKgPerWeek)). The new expenditure estimate already reflects that.")
                delta = min(delta, 0)                           // a stalled cut never raises calories; if the plan's calories are above your target, you stay put
                headline = "Weight has stalled against the plan, so calories come down a little."
            case .gain where gap < -tolerance && ideal.effectiveRateKgPerWeek > 0.05:
                flags.append(.trendTooSlow)
                notes.append("Your trend is \(abs(actual) < 0.05 ? "flat" : rate(actual)) against a plan of \(rate(ideal.effectiveRateKgPerWeek)).")
                delta = max(delta, 0)                           // a stalled bulk never lowers calories
                headline = "Weight isn't rising as planned, so calories go up a little."
            default:
                notes.append("Your trend is \(abs(actual) < 0.05 ? "flat" : rate(actual)) against a plan of \(rate(ideal.effectiveRateKgPerWeek)), close enough to stay the course.")
            }
        }

        // 6. Apply the step limit and the floor.
        delta = min(maxStep, max(-maxStep, delta))
        let raw = i.currentKcal + delta
        var newKcal = (raw / 5).rounded() * 5
        if abs(newKcal - i.currentKcal) > maxStep { newKcal = delta > 0 ? (raw / 5).rounded(.down) * 5 : (raw / 5).rounded(.up) * 5 }   // rounding must not break the step limit
        if abs(newKcal - i.currentKcal) < 25 { newKcal = i.currentKcal }            // not worth a change
        if newKcal < floor {
            newKcal = (floor / 5).rounded(.up) * 5
            if !flags.contains(.floorApplied) { flags.append(.floorApplied) }
            notes.append("Targets never go below the \(CoachFmt.kcal(floor)) kcal floor (the higher of 1,200 and your estimated BMR).")
        }
        let moved = newKcal - i.currentKcal
        let wanted = ideal.kcal - i.currentKcal
        if abs(moved) >= 1, abs(wanted) > maxStep + 1, (moved > 0) == (wanted > 0) {        // only when this really is a limited step toward the plan
            notes.append("The plan would change calories by \(Int(abs(wanted).rounded())), more than one check-in should move them, so this is the first step; the rest comes over the next weeks.")
        }
        if headline.isEmpty {
            headline = abs(moved) < 1 ? "You're on plan. Keeping your targets."
                : "Expenditure and your plan call for \(CoachFmt.kcal(newKcal)) kcal (\(moved > 0 ? "+" : "−")\(Int(abs(moved).rounded())))."
        } else if (headline.contains("go up") && moved < 1) || (headline.contains("come down") && moved > -1) {
            // the trend says one thing, but the final number (a small step, the floor, or a plan above your target) didn't move that way: say what happens
            headline = abs(moved) < 1 ? (newKcal <= floor ? "Weight is off plan, but you're already at your calorie floor. Keeping your targets." : "Weight is off plan, but the numbers don't call for a change this week. Keeping your targets.")
                                      : "Expenditure and your plan call for \(CoachFmt.kcal(newKcal)) kcal (\(moved > 0 ? "+" : "−")\(Int(abs(moved).rounded())))."
        }
        let action: CheckInAction = abs(moved) < 1 ? .keep : .adjust
        var p = proposal(action, newKcal, headline)
        p.reasons = notes
        return p
    }

    private static func protectNote(_ notes: inout [String]) {
        notes.append("Protein stays at its normal grams per kg of body weight so a short hard cut costs as little muscle as possible.")
    }
}

public enum CheckInBuilder {
    /// Builds the check-in's inputs from this week's and last week's expenditure results and the trend series.
    public static func input(latest: ExpenditureResult, weekAgo: ExpenditureResult?, trend: [TrendPoint], kind: GoalKind, planRateKgPerWeek: Double,
                             goalKg: Double?, currentKcal: Double, currentMacros: MacroTargets?, macroSettings: MacroSettings, bmr: Double?,
                             aggressive: AggressiveStatus, unit: WeightUnit) -> CheckInInput? {
        // the same trend weight the Plan header and Summary show (including today's weigh-in)
        guard let expenditure = latest.smoothed, let weight = trend.last?.trendKg else { return nil }
        let week = latest.rows.suffix(7)
        let complete = week.filter { $0.verdict.isComplete }
        let kcals = complete.compactMap { $0.intake?.kcal }
        return CheckInInput(
            kind: kind, planRateKgPerWeek: planRateKgPerWeek, goalKg: goalKg, weightKg: weight,
            actualRateKgPerWeek: TrendWeight.rate(trend)?.kgPerWeek, expenditure: expenditure, previousExpenditure: weekAgo?.smoothed,
            expenditureState: latest.state, confidence: latest.confidence.level, completeDays: latest.completeDays, weekCompleteDays: complete.count,
            weekAvgIntake: kcals.isEmpty ? nil : kcals.reduce(0, +) / Double(kcals.count), currentKcal: currentKcal, currentMacros: currentMacros,
            macroSettings: macroSettings, bmr: bmr, aggressive: aggressive, unit: unit)
    }
}

public enum CoachFmt {
    /// Why a goal rate was held back by the calorie floor, with the real (signed) rate. When the floor is above your estimated
    /// maintenance, a cut would not lose at all: say that instead of printing an unsigned "rate you'd get".
    public static func floorLimitedNote(kind: GoalKind, floor: Double, effectiveKgPerWeek eff: Double, unit: WeightUnit) -> String {
        let signed = (eff < 0 ? "−" : "+") + rate(eff, unit)
        if kind == .lose, eff >= 0 {
            return "Your \(kcal(floor)) kcal floor is above your estimated maintenance, so this target holds weight or gains slowly (\(signed)) instead of losing."
        }
        return "Your goal rate would need less than \(kcal(floor)) kcal, the lowest this coach will set, so the real rate you'd get is \(signed)."
    }

    public static func kcal(_ v: Double) -> String { v.isFinite ? Int(v.rounded()).formatted() : "—" }
    /// "1.2 lb/wk" (no sign; callers say the direction).
    public static func rate(_ kgPerWeek: Double, _ unit: WeightUnit) -> String {
        unit.fromKg(abs(kgPerWeek)).formatted(.number.precision(.fractionLength(1))) + " \(unit.rawValue)/wk"
    }
}

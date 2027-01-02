import Foundation

// Phase 4: goals, targets and the safety rules around them. Pure and unit-tested; the UI only presents what this decides.
//
// Two calorie floors, never to be confused:
//   * the COACH floor, max(1,200, 75% of estimated BMR): the app never proposes or auto-sets a target below it
//     (check-ins, goal-rate previews, phase changes). If a goal rate would need less, the rate is capped instead.
//     It used to be the full BMR, which made a fast cut (2 lb a week for most people) impossible to pick; a quarter under BMR
//     with protein held high is the deepest a planned cut goes.
//   * the MANUAL floor, 900: a number you type yourself is accepted down to here (with a warning below the coach floor)
//     and nothing, under any setting, goes lower.

public enum StrategyLimits {
    public static let coachMinKcal = 1200.0
    public static let absoluteMinKcal = 900.0
    /// The coach floor is this share of BMR (or 1,200, whichever is higher).
    public static let coachFloorShareOfBMR = 0.75
    /// Weekly rate caps as a share of body weight. 1.5% a week is as fast as a cut goes (about 2.5 lb for a 170 lb person).
    public static let maxCutPercentPerWeek = 1.5
    public static let maxBulkPercentPerWeek = 0.5
    /// Past this a cut is "aggressive": allowed, with a one-line warning, and protein is held at its full g/kg.
    public static let fastCutPercentPerWeek = 1.0
    /// One check-in moves the calorie target by at most this; half that when the data is thin.
    public static let maxCheckInStepKcal = 150.0
    public static let conservativeStepKcal = 75.0
    public static let minCompleteDaysForFullSteps = 21
    /// A deliberate below-floor cut is a short-term thing: this many days, never auto-extended.
    public static let aggressiveMaxDays = 7
    public static let dietBreakDays = 3
    public static let kcalPerKg = 7700.0

    /// max(1,200, 75% of BMR), rounded up to a multiple of 5. Without a profile there is no BMR, so 1,200.
    public static func coachFloor(bmr: Double?) -> Double { (max(coachMinKcal, (bmr ?? 0) * coachFloorShareOfBMR) / 5).rounded(.up) * 5 }

    /// A cut faster than 1% of body weight a week. The rate is still allowed; the UI says so in one line and macros keep protein high.
    public static func isFastCut(kind: GoalKind, kgPerWeek: Double, weightKg: Double) -> Bool {
        kind == .lose && weightKg > 0 && abs(kgPerWeek) / weightKg * 100 > fastCutPercentPerWeek + 1e-9
    }

    public static func maxRateKgPerWeek(for kind: GoalKind, weightKg: Double) -> Double {
        switch kind {
        case .lose: weightKg * maxCutPercentPerWeek / 100
        case .gain: weightKg * maxBulkPercentPerWeek / 100
        case .maintain: 0
        }
    }

    /// kcal/day implied by a signed weekly rate (negative = deficit).
    public static func offsetKcal(rateKgPerWeek: Double) -> Double { rateKgPerWeek * kcalPerKg / 7 }
    public static func rateKgPerWeek(offsetKcal: Double) -> Double { offsetKcal * 7 / kcalPerKg }

    /// A slider shows the stored rate rounded to 0.1 of the display unit. Saving without touching it must keep the exact stored rate
    /// (otherwise opening Goal & Plan after a unit switch silently changes it by up to 0.1 lb/wk, about 60 kcal a day).
    public static func rateKgToSave(requestedShown: Double, loadedShown: Double, storedKgPerWeek: Double, unit: WeightUnit) -> Double {
        abs(storedKgPerWeek) > 0 && requestedShown == loadedShown ? abs(storedKgPerWeek) : unit.toKg(requestedShown)
    }
}

// MARK: - Calorie target from expenditure and goal rate

public struct TargetOutcome: Sendable, Equatable {
    public var kcal: Double
    public var requestedRateKgPerWeek: Double
    /// The rate this target actually implies (can differ from the request when capped or floor-limited).
    public var effectiveRateKgPerWeek: Double
    public var offsetKcal: Double
    /// The request exceeded 1.5%/0.5% of body weight per week and was capped.
    public var rateCapped: Bool
    /// The calories would have fallen below the coach floor, so the rate was cut back instead.
    public var floorLimited: Bool
    public var floor: Double
    public var maxRateKgPerWeek: Double
}

public enum TargetPlanner {
    /// calories = expenditure ± the offset the goal rate implies, with the rate cap and the coach floor applied (in that order).
    public static func plan(expenditure: Double, kind: GoalKind, requestedRateKgPerWeek: Double, weightKg: Double, coachFloor: Double) -> TargetOutcome {
        // an unreadable expenditure must never become a NaN target: hold the floor
        guard expenditure.isFinite else {
            let k = (coachFloor / 5).rounded(.up) * 5
            return TargetOutcome(kcal: k, requestedRateKgPerWeek: requestedRateKgPerWeek, effectiveRateKgPerWeek: 0, offsetKcal: 0, rateCapped: false,
                                 floorLimited: true, floor: coachFloor, maxRateKgPerWeek: StrategyLimits.maxRateKgPerWeek(for: kind, weightKg: weightKg))
        }
        var rate: Double
        switch kind {
        case .lose: rate = -abs(requestedRateKgPerWeek)
        case .gain: rate = abs(requestedRateKgPerWeek)
        case .maintain: rate = 0
        }
        let maxRate = StrategyLimits.maxRateKgPerWeek(for: kind, weightKg: weightKg)
        var capped = false
        if abs(rate) > maxRate { rate = rate < 0 ? -maxRate : maxRate; capped = true }
        var kcal = expenditure + StrategyLimits.offsetKcal(rateKgPerWeek: rate)
        var floorLimited = false
        if kcal < coachFloor { kcal = coachFloor; floorLimited = true }
        kcal = floorLimited ? kcal : (kcal / 5).rounded() * 5
        if kcal < coachFloor { kcal = (coachFloor / 5).rounded(.up) * 5 }            // rounding must never dip under the floor
        let effective = floorLimited ? StrategyLimits.rateKgPerWeek(offsetKcal: kcal - expenditure) : rate
        return TargetOutcome(kcal: kcal, requestedRateKgPerWeek: requestedRateKgPerWeek, effectiveRateKgPerWeek: effective,
                             offsetKcal: kcal - expenditure, rateCapped: capped, floorLimited: floorLimited, floor: coachFloor, maxRateKgPerWeek: maxRate)
    }
}

// MARK: - Typing your own target

public struct ManualTargetCheck: Sendable, Equatable {
    public enum Level: Sendable { case ok, belowCoachFloor, raisedToMinimum }
    /// What is actually saved: the number you typed, but never under 900.
    public var kcal: Double
    public var level: Level
}

public enum ManualTarget {
    public static func check(_ typed: Double, coachFloor: Double) -> ManualTargetCheck {
        guard typed.isFinite else { return .init(kcal: StrategyLimits.absoluteMinKcal, level: .raisedToMinimum) }
        let k = max(typed, StrategyLimits.absoluteMinKcal)
        if typed < StrategyLimits.absoluteMinKcal { return .init(kcal: k, level: .raisedToMinimum) }
        if typed < coachFloor { return .init(kcal: k, level: .belowCoachFloor) }
        return .init(kcal: k, level: .ok)
    }
}

// MARK: - Aggressive mode (a typed target below the coach floor)

public enum AggressiveStatus: Sendable, Equatable {
    case off
    case active(day: Int)
    /// Past the 7-day limit. Never extended automatically; stays "expired" until the target is back at or above the floor.
    case expired(day: Int)

    public var day: Int? { switch self { case .off: nil; case .active(let d), .expired(let d): d } }
    public var isOn: Bool { self != .off }
}

public enum AggressiveMode {
    /// `startedOn` is the day you typed the below-floor number. A below-floor target with no recorded start counts as day 1.
    public static func status(targetKcal: Double?, coachFloor: Double, startedOn: Date?, today: Date, calendar: Calendar = .current) -> AggressiveStatus {
        guard let targetKcal, targetKcal < coachFloor else { return .off }
        guard let startedOn else { return .active(day: 1) }
        let d = (calendar.dateComponents([.day], from: calendar.startOfDay(for: startedOn), to: calendar.startOfDay(for: today)).day ?? 0) + 1
        let day = max(1, d)
        return day <= StrategyLimits.aggressiveMaxDays ? .active(day: day) : .expired(day: day)
    }
}

// MARK: - Macros

public enum MacroPreset: String, Codable, CaseIterable, Sendable {
    case balanced, lowFat, lowCarb, custom
    public var title: String { switch self { case .balanced: "Balanced"; case .lowFat: "Low fat"; case .lowCarb: "Low carb"; case .custom: "Custom" } }
    /// Fat as a share of calories (above the floor) for the presets.
    public var fatShare: Double { switch self { case .balanced: 0.27; case .lowFat: 0.18; case .lowCarb: 0.45; case .custom: 0.27 } }
}

public struct MacroSettings: Codable, Sendable, Equatable {
    /// 2.2 g/kg ≈ 1 g/lb.
    public var proteinPerKg = 2.2
    public var fatFloorPerKg = 0.8
    /// Fat is the macro that tends to get overshot: when on, fat sits at the floor and carbs take the rest.
    public var capFat = true
    public var preset = MacroPreset.balanced
    public var customFatPerKg = 1.0
    /// Grams fixed by a goal plan (set from goal weight, so it doesn't drift down as you lose). nil = by body weight.
    public var proteinGrams: Double? = nil
    /// Set by the guided diet setup; nil = the balanced default above.
    public var guided: GuidedAnswers? = nil
    public init() {}
}

public struct MacroTargets: Sendable, Equatable, Codable {
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    public var kcal: Double { 4 * protein + 4 * carbs + 9 * fat }
    public init(protein: Double, carbs: Double, fat: Double) { self.protein = protein; self.carbs = carbs; self.fat = fat }
}

public enum MacroSplit {
    public static let minFatPerKg = 0.3
    public static let maxProteinShare = 0.40

    /// Protein by body weight first, then fat (floor, or the preset's share), then carbs fill the rest.
    /// `protectProtein` (aggressive mode) keeps protein at its normal g/kg whatever the calories, squeezing fat then carbs instead.
    public static func compute(kcal: Double, weightKg: Double, settings s: MacroSettings, protectProtein: Bool = false) -> MacroTargets {
        // the guided setup has its own rules, with the protein and fat floors built in (so protein is protected in an aggressive cut too)
        if let g = s.guided { return DietSetupRules.split(g, kcal: kcal, weightKg: weightKg).targets }
        var protein = s.proteinGrams ?? s.proteinPerKg * weightKg
        if !protectProtein { protein = min(protein, maxProteinShare * kcal / 4) }
        let floorFat = s.fatFloorPerKg * weightKg
        var fat: Double
        if s.capFat { fat = floorFat }
        else if s.preset == .custom { fat = max(floorFat, s.customFatPerKg * weightKg) }
        else { fat = max(floorFat, s.preset.fatShare * kcal / 9) }
        var rest = kcal - 4 * protein - 9 * fat
        if rest < 0 {
            fat = max(minFatPerKg * weightKg, (kcal - 4 * protein) / 9)
            rest = kcal - 4 * protein - 9 * fat
            if rest < 0 {
                if !protectProtein { protein = max(0, (kcal - 9 * fat) / 4) }
                rest = 0
            }
        }
        // the same hard fat floor as the guided setup applies to the balanced default (except in an aggressive cut, which has its own squeeze):
        // never less than the larger of 0.6 g/kg and 20% of calories
        if !protectProtein {
            let floor = max(DietSetupConstants.fatFloorPerKg * weightKg, DietSetupConstants.fatFloorShareOfCalories * kcal / 9)
            // (only when it fits: in a squeeze the old rule, which keeps the macros adding up to the target, still decides)
            if fat < floor, 4 * protein + 9 * floor <= kcal { fat = floor; rest = max(0, kcal - 4 * protein - 9 * fat) }
        }
        return MacroTargets(protein: protein.rounded(), carbs: max(0, rest / 4).rounded(), fat: max(0, fat).rounded())
    }
}

// MARK: - Calorie schedule

/// Even every day, or higher on training days with the same weekly total.
public struct CalorieSchedule: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case even, training }
    public var kind = Kind.even
    /// Calendar weekday numbers, 1 = Sunday … 7 = Saturday.
    public var trainingWeekdays: Set<Int> = [2, 4, 6]
    public var bumpKcal = 200.0
    public init(kind: Kind = .even, trainingWeekdays: Set<Int> = [2, 4, 6], bumpKcal: Double = 200) {
        self.kind = kind; self.trainingWeekdays = trainingWeekdays; self.bumpKcal = bumpKcal
    }

    /// kcal for a weekday given the weekly-average target. Rest days drop just enough to pay for the training-day bump,
    /// and never below `floor`: if that would happen the bump shrinks.
    public func kcal(base: Double, weekday: Int, floor: Double) -> Double {
        let n = Double(trainingWeekdays.count)
        guard kind == .training, n > 0, n < 7 else { return base }
        let rest = 7 - n
        let maxBump = max(0, (base - floor) * rest / n)           // the most the training days can add without a rest day under the floor
        let bump = min(bumpKcal, maxBump)
        return trainingWeekdays.contains(weekday) ? base + bump : base - bump * n / rest
    }
}

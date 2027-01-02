import Foundation

/// A named goal ("visible abs") with the body fat it aims for and the rules it eats by. Adding a plan = adding an entry to `all`.
public struct GoalPlan: Sendable, Identifiable, Equatable {
    public let id, name, about: String
    /// Body fat, percent, by sex: where the plan aims, and the lowest it will ever cut to.
    public let targetMale, targetFemale, floorMale, floorFemale: Double
    /// Training that goes with it, one line each.
    public let training: [String]

    public static let visibleAbs = GoalPlan(
        id: "abs", name: "Visible Abs", about: "Lose fat slowly enough to keep your muscle, and train your abs twice a week.",
        targetMale: 12, targetFemale: 22, floorMale: 10, floorFemale: 20,
        training: ["Weighted crunch: 3 sets of 10–12, last set to failure", "Leg raise (knee raise if needed): 3 sets of 10–20", "Both twice a week"])
    public static let all = [visibleAbs]

    public static let minRate = 0.005, maxRate = 0.01       // share of body weight a week
    public static let proteinPerKgGoal = 2.2                // about 1 g per lb of goal weight
    public static let minFatGrams = 50.0
    public static let minAge = 18.0
    public static let dietBreakAfterWeeks = 12, dietBreakWeeks = 2

    public func target(for sex: BiologicalSex) -> Double { sex == .male ? targetMale : targetFemale }
    public func floor(for sex: BiologicalSex) -> Double { sex == .male ? floorMale : floorFemale }

    public struct Timeline: Sendable, Equatable {
        public var goalKg, lossKg: Double
        /// At 1% and at 0.5% of body weight a week. Always a range, never one date.
        public var weeksFast, weeksSlow: Int
        /// The weekly share that would take 60 days, only when that is inside the 1% cap.
        public var sixtyDayRate: Double?
        /// If the body fat guess is 3 points low, the goal weight and the fastest time to it.
        public var ifGuessLowKg: Double
        public var ifGuessLowWeeks: Int
    }

    public enum Eligibility: Sendable, Equatable {
        case cut(Timeline)
        /// Already at the plan's floor: no cut, maintain and train.
        case alreadyThere
        case underAge
    }

    /// Lean mass stays, the rest is fat: goal weight = lean mass / (1 - target). Assumes all loss is fat, so it's the optimistic end.
    public func evaluate(weightKg: Double, bodyFat: Double, sex: BiologicalSex, age: Double) -> Eligibility {
        guard age >= Self.minAge else { return .underAge }
        let aim = target(for: sex)
        guard bodyFat > max(aim, floor(for: sex)), weightKg > 0, bodyFat < 70 else { return .alreadyThere }
        func goal(_ bf: Double) -> Double { weightKg * (1 - bf / 100) / (1 - aim / 100) }
        func weeks(to goalKg: Double, rate: Double) -> Int { Self.weeks(from: weightKg, to: goalKg, share: rate) }
        let goalKg = goal(bodyFat), low = goal(min(69, bodyFat + 3))
        let sixty = (weightKg - goalKg) / weightKg / (60.0 / 7)
        return .cut(Timeline(goalKg: goalKg, lossKg: weightKg - goalKg, weeksFast: weeks(to: goalKg, rate: Self.maxRate),
                             weeksSlow: weeks(to: goalKg, rate: Self.minRate), sixtyDayRate: sixty <= Self.maxRate ? sixty : nil,
                             ifGuessLowKg: low, ifGuessLowWeeks: weeks(to: low, rate: Self.maxRate)))
    }

    static func weeks(from weightKg: Double, to goalKg: Double, share: Double) -> Int {
        guard goalKg < weightKg else { return 0 }
        return max(1, Int(((weightKg - goalKg) / (weightKg * share) - 1e-9).rounded(.up)))
    }

    /// The dated blocks for the plan: a cut (with a two-week break every twelve weeks), then maintaining, added to every cut.
    public func phases(timeline: Timeline, weightKg: Double, rate: Double, start: Date, calendar: Calendar = .current) -> [DietPhase] {
        let share = min(Self.maxRate, max(Self.minRate, rate))
        var weight = weightKg, day = calendar.startOfDay(for: start), out: [DietPhase] = []
        func add(_ kind: PhaseKind, weeks: Int, rateKg: Double, goal: Double?) {
            out.append(DietPhase(kind: kind, start: day, weeks: weeks, rateKgPerWeek: rateKg, goalKg: goal))
            day = calendar.date(byAdding: .day, value: weeks * 7, to: day) ?? day
        }
        while weight > timeline.goalKg + 0.05 {
            let left = Self.weeks(from: weight, to: timeline.goalKg, share: share)
            let block = min(left, Self.dietBreakAfterWeeks)
            add(.cut, weeks: block, rateKg: -weight * share, goal: timeline.goalKg)
            weight = max(timeline.goalKg, weight * (1 - share * Double(block)))
            if block < left { add(.maintain, weeks: Self.dietBreakWeeks, rateKg: 0, goal: nil) }
        }
        add(.maintain, weeks: 8, rateKg: 0, goal: nil)
        return out
    }

    /// Macro settings that give this plan's protein (by goal weight) and its fat minimum at today's weight.
    public func macros(_ current: MacroSettings, weightKg: Double, goalKg: Double) -> MacroSettings {
        var m = current
        m.guided = nil
        m.proteinGrams = (Self.proteinPerKgGoal * goalKg).rounded()
        m.fatFloorPerKg = max(m.fatFloorPerKg, Self.minFatGrams / max(weightKg, 1))
        return m
    }
}

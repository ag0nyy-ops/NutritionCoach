import Foundation

/// A daily target for one nutrient, in the nutrient's own unit (`Nutrient.unit`).
///
/// - `low`: eat at least this much. Below it the nutrient is "under".
/// - `high`: the top of the range. When `highIsLimit` is set it's a ceiling (sodium, added sugar, caffeine) and going past it is flagged;
///   otherwise it only marks the top of a healthy range (potassium 3,000 to 3,400 mg) and going past it is fine.
public struct NutrientTarget: Codable, Equatable, Hashable, Sendable {
    public var low: Double?
    public var high: Double?
    public var highIsLimit: Bool

    public init(low: Double? = nil, high: Double? = nil, highIsLimit: Bool = false) {
        self.low = low; self.high = high; self.highIsLimit = highIsLimit
    }
    public static func atLeast(_ v: Double) -> NutrientTarget { .init(low: v) }
    public static func range(_ lo: Double, _ hi: Double, limit: Bool = false) -> NutrientTarget { .init(low: lo, high: hi, highIsLimit: limit) }
    public static func atMost(_ v: Double) -> NutrientTarget { .init(high: v, highIsLimit: true) }

    /// The number the progress bar fills toward: the floor when there is one, else the ceiling.
    public var goal: Double? { low ?? high }
    /// A target with neither end set means "no target".
    public var isEmpty: Bool { low == nil && high == nil }

    /// "1,500 to 2,300 mg", "at least 400 mg", "400 mg or under".
    public func text(_ unit: NutrientUnit) -> String {
        func f(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) }
        switch (low, high) {
        case let (lo?, hi?): return "\(f(lo)) to \(f(hi)) \(unit.rawValue)"
        case let (lo?, nil): return "\(f(lo)) \(unit.rawValue)"
        case let (nil, hi?): return "\(f(hi)) \(unit.rawValue) or under"
        case (nil, nil): return "No target"
        }
    }
}

/// The groups the Summary cards and the daily nutrient screen use. Different from `NutrientGroup` (the food panel's sections):
/// these are the groups a lifter cares about day to day.
public enum NutrientBoardGroup: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case electrolytes, keyMinerals, vitamins, other
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .electrolytes: "Electrolytes"
        case .keyMinerals: "Key Minerals"
        case .vitamins: "Vitamins"
        case .other: "Fiber, Sugar & Caffeine"
        }
    }

    public var nutrients: [Nutrient] {
        switch self {
        case .electrolytes: [.sodium, .potassium, .magnesium, .calcium, .phosphorus, .chloride]
        case .keyMinerals: [.iron, .zinc, .copper, .manganese, .selenium, .iodine]
        case .vitamins: [.vitaminA, .vitaminC, .vitaminD, .vitaminE, .vitaminK, .thiamin, .riboflavin, .niacin, .pantothenicAcid,
                         .vitaminB6, .biotin, .folate, .vitaminB12]
        case .other: [.fiber, .addedSugar, .caffeine]
        }
    }

    /// The nutrients the daily screen shows first and marks: the three that move most with sweat and weight cuts.
    public static let highlighted: [Nutrient] = [.sodium, .potassium, .magnesium]

    /// Every nutrient that has a place on the board, in board order.
    public static var allNutrients: [Nutrient] { allCases.flatMap(\.nutrients) }
}

public enum NutrientTargets {
    /// Default daily targets for an 18-year-old male wrestler and lifter.
    ///
    /// The electrolyte, fiber, added sugar and caffeine numbers are Jay's own ranges. Everything else is the RDA (or AI where there is
    /// no RDA) for males in the 14 to 18 years group, which is the group an 18-year-old falls in. Source: National Academies of Sciences,
    /// Engineering, and Medicine, Dietary Reference Intakes (summary tables, NBK56068), as tabulated by Health Canada,
    /// "Dietary Reference Intakes Tables: Reference Values for Vitamins" and "... for Elements" (checked Dec 2026).
    /// Notes where the two differ: magnesium RDA for 14 to 18 is 410 mg (400 is the 19 to 30 value, Jay's pick); the upper ends of
    /// calcium (1,300) and phosphorus (1,250) are the 14 to 18 RDAs and the lower ends (1,000 and 700) the adult ones; potassium
    /// 3,000 mg is the 14 to 18 AI and 3,400 the adult AI; sodium 1,500 mg is the AI and 2,300 mg the Chronic Disease Risk Reduction
    /// intake, so it is a ceiling. Every value is editable in Settings.
    public static let defaults: [Nutrient: NutrientTarget] = [
        // electrolytes (Jay's ranges)
        .sodium: .range(1500, 2300, limit: true),
        .chloride: .atLeast(2300),                 // AI 2,300 mg
        .potassium: .range(3000, 3400),
        .magnesium: .atLeast(400),
        .calcium: .range(1000, 1300),
        .phosphorus: .range(700, 1250),
        // fiber, sugar, caffeine (Jay's ranges)
        .fiber: .range(25, 38),
        .addedSugar: .atMost(36),
        .caffeine: .atMost(400),
        // key minerals, males 14 to 18
        .iron: .atLeast(11),                       // RDA 11 mg
        .zinc: .atLeast(11),                       // RDA 11 mg
        .copper: .atLeast(0.89),                   // RDA 890 mcg (stored in mg)
        .manganese: .atLeast(2.2),                 // AI 2.2 mg
        .selenium: .atLeast(55),                   // RDA 55 mcg
        .iodine: .atLeast(150),                    // RDA 150 mcg
        // vitamins, males 14 to 18
        .vitaminA: .atLeast(900),                  // RDA 900 mcg RAE
        .vitaminC: .atLeast(75),                   // RDA 75 mg
        .vitaminD: .atLeast(15),                   // RDA 15 mcg (600 IU)
        .vitaminE: .atLeast(15),                   // RDA 15 mg
        .vitaminK: .atLeast(75),                   // AI 75 mcg
        .thiamin: .atLeast(1.2),                   // RDA 1.2 mg
        .riboflavin: .atLeast(1.3),                // RDA 1.3 mg
        .niacin: .atLeast(16),                     // RDA 16 mg NE
        .pantothenicAcid: .atLeast(5),             // AI 5 mg
        .vitaminB6: .atLeast(1.3),                 // RDA 1.3 mg
        .biotin: .atLeast(25),                     // AI 25 mcg
        .folate: .atLeast(400),                    // RDA 400 mcg DFE
        .vitaminB12: .atLeast(2.4),                // RDA 2.4 mcg
    ]

    /// Defaults with your edits on top. Overrides are keyed by `Nutrient.rawValue`; an empty override clears that nutrient's target.
    public static func resolved(overrides: [String: NutrientTarget]) -> [Nutrient: NutrientTarget] {
        var out = defaults
        for (k, t) in overrides {
            guard let n = Nutrient(rawValue: k) else { continue }
            out[n] = t.isEmpty ? nil : t
        }
        return out
    }
}

/// Where one nutrient stands today against its target.
public enum NutrientStanding: Int, Sendable, Comparable {
    /// Below the floor. Sorted first: it's what needs food.
    case under = 0
    /// Past a ceiling (sodium over 2,300 mg, caffeine over 400 mg).
    case overLimit = 1
    /// Inside the target (or no floor and under the ceiling).
    case onTarget = 2
    /// Logged, but there's no target to compare with.
    case noTarget = 3
    /// Nothing you ate today lists it. Never a deficiency and never 0.
    case notLogged = 4

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var label: String {
        switch self {
        case .under: "Low"
        case .overLimit: "Over"
        case .onTarget: "On target"
        case .noTarget: ""
        case .notLogged: "Not logged"
        }
    }
}

public struct NutrientProgress: Identifiable, Equatable, Sendable {
    public let nutrient: Nutrient
    /// Today's total, or nil when nothing logged lists it.
    public let amount: Double?
    /// Only some of the foods list it, so the real total is higher than `amount`.
    public let partial: Bool
    public let target: NutrientTarget?
    public var id: String { nutrient.rawValue }

    public init(nutrient: Nutrient, amount: Double?, partial: Bool = false, target: NutrientTarget?) {
        self.nutrient = nutrient; self.amount = amount; self.partial = partial; self.target = target
    }

    public var standing: NutrientStanding {
        guard let amount else { return .notLogged }
        guard let target, !target.isEmpty else { return .noTarget }
        if let lo = target.low, amount < lo { return .under }
        if target.highIsLimit, let hi = target.high, amount > hi { return .overLimit }
        return .onTarget
    }

    /// Share of the goal eaten (0 when not logged). Can pass 1.
    public var fraction: Double {
        guard let amount, let g = target?.goal, g > 0 else { return 0 }
        return amount / g
    }
}

public enum NutrientBoard {
    /// One row per nutrient, from the day's summed panel (`NutrientMath.sum`).
    public static func rows(_ nutrients: [Nutrient], amounts: NutrientAmounts, partial: Set<String> = [],
                            targets: [Nutrient: NutrientTarget]) -> [NutrientProgress] {
        nutrients.map { n in
            NutrientProgress(nutrient: n, amount: amounts[n.rawValue], partial: partial.contains(n.rawValue), target: targets[n])
        }
    }

    /// Card order: what's furthest under target first (lowest share of its floor), then anything over a ceiling, then on target,
    /// then rows with no target, then rows nothing logged lists. "Not logged" never counts as under: unknown isn't a deficiency.
    /// Ties keep the nutrients' own order.
    public static func sortedByNeed(_ rows: [NutrientProgress]) -> [NutrientProgress] {
        rows.enumerated().sorted { a, b in
            let sa = a.element.standing, sb = b.element.standing
            if sa != sb { return sa < sb }
            if sa == .under || sa == .overLimit, a.element.fraction != b.element.fraction {
                return sa == .under ? a.element.fraction < b.element.fraction : a.element.fraction > b.element.fraction
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Only the logged rows under their floor, furthest under first.
    public static func furthestUnder(_ rows: [NutrientProgress]) -> [NutrientProgress] {
        sortedByNeed(rows).filter { $0.standing == .under }
    }
}

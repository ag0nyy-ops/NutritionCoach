import Foundation

/// A ceiling for one nutrient, and what kind of ceiling it is.
public struct NutrientLimit: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Fine in small amounts, risky in large ones: sodium, saturated and trans fat, added sugar, caffeine. Cheap junk food runs these up fast.
        case riskyHigh
        /// The Tolerable Upper Intake Level for a vitamin or mineral. Food alone rarely reaches it; supplements and fortified foods can.
        case upperIntake
    }
    public let nutrient: Nutrient
    public let ceiling: Double              // in the nutrient's own unit
    public let kind: Kind
}

public enum NutrientLimits {
    /// Published ceilings: sodium, saturated fat and added sugar from the Dietary Guidelines' Daily Values, trans fat from the
    /// FDA's "as low as possible" guidance (2 g is a conservative cap), caffeine from the FDA's 400 mg, and the National Academies'
    /// Tolerable Upper Intake Levels for vitamins and minerals (males 14 to 18, the same group as the default targets; `adultUpper` from 19).
    /// Nutrients with no established ceiling (potassium, vitamin K, B12, thiamin, riboflavin, biotin, pantothenic acid) are left out,
    /// never given an invented one.
    ///
    /// Also left out: magnesium (its upper level covers supplements and medicine only), niacin, folate and vitamin E (supplements and
    /// fortified foods only) and vitamin A (preformed retinol only). A food log can't tell those apart from what food has naturally,
    /// so warning on the food total would be wrong. A ceiling you set yourself in Settings still applies.
    public static let table: [Nutrient: NutrientLimit] = {
        func r(_ n: Nutrient, _ c: Double) -> (Nutrient, NutrientLimit) { (n, .init(nutrient: n, ceiling: c, kind: .riskyHigh)) }
        func u(_ n: Nutrient, _ c: Double) -> (Nutrient, NutrientLimit) { (n, .init(nutrient: n, ceiling: c, kind: .upperIntake)) }
        return Dictionary(uniqueKeysWithValues: [
            r(.sodium, 2300), r(.saturatedFat, 20), r(.addedSugar, 50), r(.transFat, 2), r(.caffeine, 400),
            u(.vitaminC, 1800), u(.vitaminD, 100), u(.vitaminB6, 80),
            u(.calcium, 3000), u(.iron, 45), u(.phosphorus, 4000), u(.zinc, 34), u(.copper, 8), u(.manganese, 9),
            u(.selenium, 400), u(.iodine, 900), u(.chloride, 3600)])
    }()

    /// Upper levels that change at 19.
    static let adultUpper: [Nutrient: Double] = [.vitaminC: 2000, .vitaminB6: 100, .calcium: 2500, .zinc: 40, .copper: 10, .manganese: 11, .iodine: 1100]

    /// The ceiling in force: your own ceiling when you set one in Settings, else the published one.
    /// `age` in years; unknown counts as the 14 to 18 group, the same as the default targets.
    public static func limit(for n: Nutrient, targets: [Nutrient: NutrientTarget], age: Double? = nil) -> NutrientLimit? {
        if let t = targets[n], t.highIsLimit, let hi = t.high { return NutrientLimit(nutrient: n, ceiling: hi, kind: table[n]?.kind ?? .riskyHigh) }
        if let age, age >= 19, let hi = adultUpper[n] { return NutrientLimit(nutrient: n, ceiling: hi, kind: .upperIntake) }
        return table[n]
    }
    public static func all(targets: [Nutrient: NutrientTarget], age: Double? = nil) -> [NutrientLimit] {
        Nutrient.allCases.compactMap { limit(for: $0, targets: targets, age: age) }
    }
}

/// Where one nutrient stands against its ceiling today.
public struct LimitStatus: Identifiable, Equatable, Sendable {
    public enum Level: Int, Sendable, Comparable { case notLogged, fine, close, over
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue } }
    public let limit: NutrientLimit
    public let amount: Double?
    public let partial: Bool                // only some foods list it, so the real total is higher
    public var id: String { limit.nutrient.rawValue }
    public var fraction: Double { amount.map { $0 / limit.ceiling } ?? 0 }
    public var level: Level {
        guard amount != nil else { return .notLogged }
        return fraction >= 1 ? .over : fraction >= LimitWatch.closeAt ? .close : .fine
    }
    public var left: Double { max(0, limit.ceiling - (amount ?? 0)) }
    /// "close to the limit", "over the limit": the plain word that goes next to the number.
    public var word: String { level == .over ? "Over" : level == .close ? "Close" : "" }
    public var advice: String? {
        guard level >= .close else { return nil }
        let name = limit.nutrient.displayName
        switch (level, limit.kind) {
        case (.over, .riskyHigh): return "\(name) is over its daily limit. Go easy on it for the rest of the day."
        case (.over, .upperIntake): return "\(name) is above its upper intake level. From food alone that is unusual; check supplements and fortified foods."
        case (_, .riskyHigh): return "\(name) is close to its daily limit. Pick lower-\(name.lowercased()) options for what's left."
        case (_, .upperIntake): return "\(name) is near its upper intake level. More from supplements or fortified foods would push it past."
        }
    }
}

public enum LimitWatch {
    /// A warning shows from 80% of the ceiling.
    public static let closeAt = 0.8

    /// Every nutrient that has a ceiling, closest to it first. Nutrients nothing logged lists come last, as "not logged".
    public static func statuses(amounts: NutrientAmounts, partial: Set<String>, targets: [Nutrient: NutrientTarget], age: Double? = nil) -> [LimitStatus] {
        NutrientLimits.all(targets: targets, age: age)
            .map { LimitStatus(limit: $0, amount: amounts[$0.nutrient.rawValue], partial: partial.contains($0.nutrient.rawValue)) }
            .enumerated().sorted { a, b in
                if (a.element.amount == nil) != (b.element.amount == nil) { return a.element.amount != nil }
                if a.element.fraction != b.element.fraction { return a.element.fraction > b.element.fraction }
                return a.offset < b.offset
            }.map(\.element)
    }

    /// Room left under each ceiling today, for the meal generator. Only nutrients something logged lists have an entry in `amounts`;
    /// the rest start from zero.
    public static func headroom(amounts: NutrientAmounts, targets: [Nutrient: NutrientTarget], age: Double? = nil) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: NutrientLimits.all(targets: targets, age: age).map {
            ($0.nutrient.rawValue, max(0, $0.ceiling - (amounts[$0.nutrient.rawValue] ?? 0)))
        })
    }
}

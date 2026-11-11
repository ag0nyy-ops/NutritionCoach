import Foundation

// Guided diet setup: five plain-language answers become a protein / carbs / fat split of the calorie target.
// Deterministic and pure (docs/diet-setup-proposal.md has the reasoning and sources). Calories are never changed here, only how they are split.

public enum DietGoal: String, Codable, CaseIterable, Sendable { case lose, maintain, gain }
public enum TrainingKind: String, Codable, CaseIterable, Sendable { case none, light, strength, endurance }
public enum CarbFatPreference: String, Codable, CaseIterable, Sendable { case moreCarbs, noPreference, moreFat }
public enum HungerPattern: String, Codable, CaseIterable, Sendable { case proteinFat, carbs, unsure }

public enum Staple: String, Codable, CaseIterable, Sendable, Hashable {
    case rice, pasta, bread, potatoes, oats
    case chicken, fish, eggs, dairy, beef
    case nuts, oil, cheese, avocado
    public enum Category: Sendable { case carb, protein, fat }
    public var category: Category {
        switch self {
        case .rice, .pasta, .bread, .potatoes, .oats: .carb
        case .chicken, .fish, .eggs, .dairy, .beef: .protein
        case .nuts, .oil, .cheese, .avocado: .fat
        }
    }
}

/// Every number the rules use, in one place.
public enum DietSetupConstants {
    public static let baseProteinPerKg = 1.6
    public static let goalProteinDelta: [DietGoal: Double] = [.lose: 0.4, .maintain: 0, .gain: 0.2]
    public static let strengthProteinDelta = 0.2
    public static let proteinFatHungerProteinDelta = 0.2
    /// Floors and caps that always apply.
    public static let proteinFloorPerKg = 1.6
    public static let proteinCapPerKg = 2.6
    public static let proteinCapShareOfCalories = 0.40
    public static let fatFloorPerKg = 0.6
    public static let fatFloorShareOfCalories = 0.20
    public static let fatShareMin = 0.20
    public static let fatShareMax = 0.45
    public static let carbsNoteBelowGrams = 50.0
    /// Fat as a share of calories before the adjustments.
    public static let fatShareByPreference: [CarbFatPreference: Double] = [.moreCarbs: 0.22, .noPreference: 0.27, .moreFat: 0.40]
    public static let hungerFatShareDelta = 0.03          // fuller on protein and fat: +, fuller on carbs: -
    public static let staplesFatShareDelta = 0.02         // two or more carb staples: -, two or more fat staples: +
    public static let staplesThreshold = 2
    public static let enduranceFatShareDelta = -0.03
}

public struct GuidedAnswers: Codable, Equatable, Sendable {
    public var goal = DietGoal.maintain
    public var training = TrainingKind.light
    public var carbFat = CarbFatPreference.noPreference
    public var hunger = HungerPattern.unsure
    public var staples: Set<Staple> = []
    /// Set when the numbers were edited on the summary screen. Floors and caps still apply to them.
    public var proteinPerKgOverride: Double?
    public var fatShareOverride: Double?
    public init() {}
    public init(goal: DietGoal, training: TrainingKind, carbFat: CarbFatPreference, hunger: HungerPattern, staples: Set<Staple> = []) {
        self.goal = goal; self.training = training; self.carbFat = carbFat; self.hunger = hunger; self.staples = staples
    }
}

public struct DietSplit: Sendable, Equatable {
    public enum Note: String, Sendable, Equatable {
        case proteinAtFloor, fatAtFloor, proteinCapped, fatShareCapped, lowCarbs
        /// The protein and fat floors don't fit the calories; carbs are zero and the total is above the target.
        case floorsDoNotFit
        public var text: String {
            switch self {
            case .proteinAtFloor: "Protein is at its minimum of 1.6 g per kg."
            case .fatAtFloor: "Fat is at its minimum (the larger of 0.6 g per kg and 20% of calories)."
            case .proteinCapped: "Protein is capped at 2.6 g per kg and 40% of calories."
            case .fatShareCapped: "Fat is capped at 45% of calories."
            case .lowCarbs: "Carbs are under 50 g a day."
            case .floorsDoNotFit: "At this calorie level the protein and fat minimums leave no room for carbs."
            }
        }
    }
    public var targets: MacroTargets
    public var proteinPerKg: Double
    public var fatShare: Double
    public var notes: [Note]
}

public enum DietSetupRules {
    public typealias K = DietSetupConstants

    /// The protein g/kg and fat share the answers ask for, before floors and caps.
    public static func requested(_ a: GuidedAnswers) -> (proteinPerKg: Double, fatShare: Double) {
        var ppk = K.baseProteinPerKg + (K.goalProteinDelta[a.goal] ?? 0)
        if a.training == .strength { ppk += K.strengthProteinDelta }
        if a.hunger == .proteinFat { ppk += K.proteinFatHungerProteinDelta }

        var share = K.fatShareByPreference[a.carbFat] ?? 0.27
        switch a.hunger { case .proteinFat: share += K.hungerFatShareDelta; case .carbs: share -= K.hungerFatShareDelta; case .unsure: break }
        let carbStaples = a.staples.filter { $0.category == .carb }.count, fatStaples = a.staples.filter { $0.category == .fat }.count
        if carbStaples >= K.staplesThreshold { share -= K.staplesFatShareDelta }
        if fatStaples >= K.staplesThreshold { share += K.staplesFatShareDelta }
        if a.training == .endurance { share += K.enduranceFatShareDelta }
        return (a.proteinPerKgOverride ?? ppk, a.fatShareOverride ?? share)
    }

    public static func split(_ a: GuidedAnswers, kcal: Double, weightKg: Double) -> DietSplit {
        let kg = max(1, weightKg), kcal = max(0, kcal)
        var notes: [DietSplit.Note] = []
        let want = requested(a)

        // protein: asked-for g/kg, held to the per-kg cap and (when it can) the 40% share cap; never below the floor
        var ppk = min(max(want.proteinPerKg, K.proteinFloorPerKg), K.proteinCapPerKg)
        if ppk != want.proteinPerKg { notes.append(want.proteinPerKg < K.proteinFloorPerKg ? .proteinAtFloor : .proteinCapped) }
        var protein = ppk * kg
        let shareCap = K.proteinCapShareOfCalories * kcal / 4
        if protein > shareCap { protein = max(shareCap, K.proteinFloorPerKg * kg); if !notes.contains(.proteinCapped), protein < ppk * kg { notes.append(.proteinCapped) } }
        ppk = protein / kg

        // fat: asked-for share of calories (20 to 45%), never below the floor (the larger of 0.6 g/kg and 20% of calories)
        let share = min(max(want.fatShare, K.fatShareMin), K.fatShareMax)
        if share != want.fatShare, want.fatShare > K.fatShareMax { notes.append(.fatShareCapped) }
        let floor = max(K.fatFloorPerKg * kg, K.fatFloorShareOfCalories * kcal / 9)
        var fat = share * kcal / 9
        if fat < floor { fat = floor; notes.append(.fatAtFloor) }

        // carbs are what's left
        var carbs = (kcal - 4 * protein - 9 * fat) / 4
        if carbs < 0 { carbs = 0; notes.append(.floorsDoNotFit) }
        else if carbs < K.carbsNoteBelowGrams { notes.append(.lowCarbs) }

        let t = MacroTargets(protein: protein.rounded(), carbs: carbs.rounded(), fat: fat.rounded())
        return DietSplit(targets: t, proteinPerKg: ppk, fatShare: kcal > 0 ? fat * 9 / kcal : share, notes: notes)
    }
}

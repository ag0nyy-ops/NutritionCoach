import Foundation

/// A unit, spelled the way `HKUnit(from:)` parses it, so the HealthKit side never needs a switch.
public enum HealthUnit: String, Codable, Hashable, Sendable {
    case kilocalorie = "kcal"
    case gram = "g"
    case milligram = "mg"
    case microgram = "mcg"
    case milliliter = "mL"
    case kilogram = "kg"
    case centimeter = "cm"
    case count = "count"
    case minute = "min"
    case beatsPerMinute = "count/min"
    case millisecond = "ms"
    /// HealthKit stores percent as a fraction: 0.18 means 18 %.
    case percent = "%"
}

/// One Apple Health quantity type, by its full `HKQuantityTypeIdentifier` raw value, and the unit every app uses for it.
///
/// Open on purpose: NutritionCoach writes dozens of micronutrients. Any identifier works, as long as it is a real
/// `HKQuantityTypeIdentifier` raw value (the HealthKit backend checks that at runtime and skips unknown ones).
public struct HealthQuantity: Hashable, Codable, Sendable, CustomStringConvertible {
    /// For example `HKQuantityTypeIdentifierDietaryProtein`.
    public let identifier: String
    public let unit: HealthUnit
    /// Cumulative types add up over a day (energy, water, steps). Discrete ones are averaged or taken latest (weight, heart rate).
    public let isCumulative: Bool

    public init(identifier: String, unit: HealthUnit, isCumulative: Bool) {
        self.identifier = identifier
        self.unit = unit
        self.isCumulative = isCumulative
    }

    /// Builds one from the part after `HKQuantityTypeIdentifier`, like `"DietaryVitaminC"`. NutritionCoach's `Nutrient.healthKitName` is in this form.
    public init(healthKitName name: String, unit: HealthUnit, isCumulative: Bool = true) {
        self.init(identifier: "HKQuantityTypeIdentifier" + name, unit: unit, isCumulative: isCumulative)
    }

    public var description: String { identifier.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "") }

    // MARK: Food and drink

    public static let dietaryEnergy = HealthQuantity(healthKitName: "DietaryEnergyConsumed", unit: .kilocalorie)
    public static let protein = HealthQuantity(healthKitName: "DietaryProtein", unit: .gram)
    public static let carbohydrates = HealthQuantity(healthKitName: "DietaryCarbohydrates", unit: .gram)
    public static let fat = HealthQuantity(healthKitName: "DietaryFatTotal", unit: .gram)
    public static let saturatedFat = HealthQuantity(healthKitName: "DietaryFatSaturated", unit: .gram)
    public static let fiber = HealthQuantity(healthKitName: "DietaryFiber", unit: .gram)
    public static let sugar = HealthQuantity(healthKitName: "DietarySugar", unit: .gram)
    public static let cholesterol = HealthQuantity(healthKitName: "DietaryCholesterol", unit: .milligram)
    public static let sodium = HealthQuantity(healthKitName: "DietarySodium", unit: .milligram)
    public static let potassium = HealthQuantity(healthKitName: "DietaryPotassium", unit: .milligram)
    public static let magnesium = HealthQuantity(healthKitName: "DietaryMagnesium", unit: .milligram)
    public static let water = HealthQuantity(healthKitName: "DietaryWater", unit: .milliliter)
    public static let caffeine = HealthQuantity(healthKitName: "DietaryCaffeine", unit: .milligram)

    /// Energy plus the three macros: what NutritionCoach's food log and calorie target are built on.
    public static let macros: [HealthQuantity] = [.dietaryEnergy, .protein, .carbohydrates, .fat]

    // MARK: Activity

    public static let activeEnergy = HealthQuantity(healthKitName: "ActiveEnergyBurned", unit: .kilocalorie)
    public static let basalEnergy = HealthQuantity(healthKitName: "BasalEnergyBurned", unit: .kilocalorie)
    public static let steps = HealthQuantity(healthKitName: "StepCount", unit: .count)
    public static let exerciseTime = HealthQuantity(healthKitName: "AppleExerciseTime", unit: .minute)

    // MARK: Body

    public static let bodyMass = HealthQuantity(healthKitName: "BodyMass", unit: .kilogram, isCumulative: false)
    public static let bodyFat = HealthQuantity(healthKitName: "BodyFatPercentage", unit: .percent, isCumulative: false)
    public static let leanBodyMass = HealthQuantity(healthKitName: "LeanBodyMass", unit: .kilogram, isCumulative: false)
    public static let height = HealthQuantity(healthKitName: "Height", unit: .centimeter, isCumulative: false)

    // MARK: Heart

    public static let heartRate = HealthQuantity(healthKitName: "HeartRate", unit: .beatsPerMinute, isCumulative: false)
    public static let restingHeartRate = HealthQuantity(healthKitName: "RestingHeartRate", unit: .beatsPerMinute, isCumulative: false)
    public static let heartRateVariability = HealthQuantity(healthKitName: "HeartRateVariabilitySDNN", unit: .millisecond, isCumulative: false)

    /// Every named type above.
    public static let catalog: [HealthQuantity] = [
        .dietaryEnergy, .protein, .carbohydrates, .fat, .saturatedFat, .fiber, .sugar, .cholesterol, .sodium, .potassium, .magnesium,
        .water, .caffeine, .activeEnergy, .basalEnergy, .steps, .exerciseTime, .bodyMass, .bodyFat, .leanBodyMass, .height,
        .heartRate, .restingHeartRate, .heartRateVariability,
    ]
}

/// Anything an app can ask Health permission for.
public enum HealthDataType: Hashable, Codable, Sendable, CustomStringConvertible {
    case quantity(HealthQuantity)
    /// `HKCategoryTypeIdentifierSleepAnalysis`.
    case sleep
    /// `HKObjectType.workoutType()`.
    case workout

    public var description: String {
        switch self {
        case .quantity(let q): q.description
        case .sleep: "SleepAnalysis"
        case .workout: "Workout"
        }
    }
}

public extension Set where Element == HealthDataType {
    static func quantities(_ qs: [HealthQuantity]) -> Set<HealthDataType> { Set(qs.map { .quantity($0) }) }
}

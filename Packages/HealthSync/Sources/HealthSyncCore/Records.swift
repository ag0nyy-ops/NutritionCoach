import Foundation

// MARK: - What the apps hand in

/// One logged food or drink: a name, a moment and its amounts. Saved to Health as one "food" entry (an `HKCorrelation` of
/// type `.food`), the same shape NutritionCoach and Liquid already write, so the Health app lists it under the food's name.
///
/// Amounts are for the whole entry, in each quantity's own unit (kcal, g, mg, mL). Zero and negative amounts are not saved.
public struct DietaryEntry: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var date: Date
    public var amounts: [HealthQuantity: Double]

    public init(id: UUID = UUID(), name: String, date: Date, amounts: [HealthQuantity: Double]) {
        self.id = id
        self.name = name
        self.date = date
        self.amounts = amounts
    }

    public subscript(q: HealthQuantity) -> Double {
        get { amounts[q] ?? 0 }
        set { amounts[q] = newValue }
    }

    public var macros: Macros {
        Macros(kcal: self[.dietaryEnergy], protein: self[.protein], carbs: self[.carbohydrates], fat: self[.fat])
    }

    /// Only the amounts Health will accept: finite and above zero.
    public var savableAmounts: [HealthQuantity: Double] {
        amounts.filter { $0.value.isFinite && $0.value > 0 }
    }
}

/// Energy and the three macros.
public struct Macros: Hashable, Codable, Sendable {
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double

    public init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0) {
        self.kcal = kcal
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    public static let zero = Macros()

    public static func + (a: Macros, b: Macros) -> Macros {
        Macros(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat)
    }

    /// Energy from the macros (4/4/9), for entries that carry macros but no energy.
    public var kcalFromMacros: Double { protein * 4 + carbs * 4 + fat * 9 }
}

/// A finished workout to save.
public struct WorkoutRecord: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: WorkoutKind
    public var start: Date
    public var end: Date
    /// Only a measured value (an Apple Watch session). Leave nil on iPhone: the phone doesn't measure it.
    public var activeEnergyKcal: Double?
    /// Optional title, stored as metadata (for example "Push + upper").
    public var title: String?
    public var indoor: Bool

    public init(id: UUID = UUID(), kind: WorkoutKind, start: Date, end: Date, activeEnergyKcal: Double? = nil, title: String? = nil, indoor: Bool = true) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.activeEnergyKcal = activeEnergyKcal
        self.title = title
        self.indoor = indoor
    }
}

/// The workout types the apps use. The HealthKit backend maps each to an `HKWorkoutActivityType` by name.
public enum WorkoutKind: String, CaseIterable, Codable, Hashable, Sendable {
    case traditionalStrength, functionalStrength, coreTraining, highIntensityInterval, flexibility, cooldown
    case running, walking, cycling, trackAndField, wrestling, americanFootball, other
}

/// One stretch of a night, with the same raw values as `HKCategoryValueSleepAnalysis`.
public enum SleepStage: Int, CaseIterable, Codable, Hashable, Sendable {
    case inBed = 0
    case asleepUnspecified = 1
    case awake = 2
    case asleepCore = 3
    case asleepDeep = 4
    case asleepREM = 5

    public var isAsleep: Bool {
        switch self {
        case .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM: true
        case .inBed, .awake: false
        }
    }

    /// Core, deep or REM: written by an Apple Watch (or another staging tracker), not just "asleep".
    public var isStaged: Bool { self == .asleepCore || self == .asleepDeep || self == .asleepREM }
}

public struct SleepSegment: Hashable, Sendable {
    public var stage: SleepStage
    public var start: Date
    public var end: Date

    public init(stage: SleepStage, start: Date, end: Date) {
        self.stage = stage
        self.start = start
        self.end = end
    }
}

// MARK: - What the backend stores and returns

/// Who wrote a sample, as HealthKit reports it (`HKSource`).
public struct SampleSource: Hashable, Codable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// One quantity sample. `value` is in `quantity.unit`.
public struct QuantitySample: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var quantity: HealthQuantity
    public var value: Double
    public var start: Date
    public var end: Date
    /// String metadata only. The food name travels as `HealthSyncKey.foodName` (the backend maps it to `HKMetadataKeyFoodType`).
    public var metadata: [String: String]
    /// Nil on the way in; filled in by the store on the way out.
    public var source: SampleSource?

    public init(id: UUID = UUID(), quantity: HealthQuantity, value: Double, start: Date, end: Date? = nil,
                metadata: [String: String] = [:], source: SampleSource? = nil) {
        self.id = id
        self.quantity = quantity
        self.value = value
        self.start = start
        self.end = end ?? start
        self.metadata = metadata
        self.source = source
    }
}

/// A food entry as stored: an `HKCorrelation` of type `.food` and its member samples.
public struct FoodSample: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var metadata: [String: String]
    public var members: [QuantitySample]
    public var source: SampleSource?

    public init(id: UUID = UUID(), start: Date, end: Date? = nil, metadata: [String: String], members: [QuantitySample], source: SampleSource? = nil) {
        self.id = id
        self.start = start
        self.end = end ?? start
        self.metadata = metadata
        self.members = members
        self.source = source
    }
}

public struct WorkoutSample: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: WorkoutKind
    public var start: Date
    public var end: Date
    public var indoor: Bool
    public var activeEnergyKcal: Double?
    public var metadata: [String: String]
    public var source: SampleSource?

    public init(id: UUID = UUID(), kind: WorkoutKind, start: Date, end: Date, indoor: Bool = true, activeEnergyKcal: Double? = nil,
                metadata: [String: String] = [:], source: SampleSource? = nil) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = end
        self.indoor = indoor
        self.activeEnergyKcal = activeEnergyKcal
        self.metadata = metadata
        self.source = source
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

public struct SleepSample: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var stage: SleepStage
    public var start: Date
    public var end: Date
    public var metadata: [String: String]
    public var source: SampleSource?

    public init(id: UUID = UUID(), stage: SleepStage, start: Date, end: Date, metadata: [String: String] = [:], source: SampleSource? = nil) {
        self.id = id
        self.stage = stage
        self.start = start
        self.end = end
        self.metadata = metadata
        self.source = source
    }

    public var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// What to delete or watch.
public enum RecordKind: Hashable, Sendable {
    /// Food correlations and their members. `members` lists the quantity types to sweep too, in case a member outlived its entry.
    case food(members: Set<HealthQuantity>)
    case quantity(HealthQuantity)
    case workout
    case sleep
}

/// Whether this app may write a type. Read access is never knowable: HealthKit hides a denied read as "no data".
public enum WriteStatus: Sendable, Hashable {
    case notDetermined, denied, authorized
}

/// How often HealthKit may wake the app for new data (`HKUpdateFrequency`).
public enum UpdateFrequency: Sendable, Hashable {
    case immediate, hourly, daily, weekly
}

/// One value per calendar day, oldest first.
public struct DayValue: Hashable, Sendable {
    public var day: Date
    public var value: Double

    public init(day: Date, value: Double) {
        self.day = day
        self.value = value
    }
}

public enum HealthSyncError: Error, Equatable, Sendable {
    case unavailable
    case notAuthorized(HealthDataType)
    case invalidRange
    case unknownType(String)
}

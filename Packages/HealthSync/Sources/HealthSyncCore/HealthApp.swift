import Foundation

/// The four health apps. Every sample one of them writes is tagged with its app, so the others can tell who wrote what.
public enum HealthApp: String, CaseIterable, Codable, Hashable, Sendable {
    case nutrition, liquid, workout, alarm

    public var displayName: String {
        switch self {
        case .nutrition: "Nutrition"
        case .liquid: "Liquid"
        case .workout: "Workout"
        case .alarm: "Smart Alarm"
        }
    }

    /// The per-entry metadata key each app wrote before HealthSync existed. HealthSync keeps writing it, so data already in
    /// Health and the apps' current import filters keep working: NutritionCoach skips anything with `NutritionCoachEntryID`,
    /// and Liquid skips anything with `LiquidEntryID`.
    public var legacyEntryKey: String {
        switch self {
        case .nutrition: "NutritionCoachEntryID"
        case .liquid: "LiquidEntryID"
        case .workout: "WorkoutEntryID"
        case .alarm: "SmartAlarmEntryID"
        }
    }

    /// Bundle IDs the app has shipped under on Jay's devices. Only a fallback, for samples written before the tag existed
    /// (for example workouts the workout app saved with no metadata). Rename-safe: add the new ID, keep the old one.
    public var knownBundleIDs: Set<String> {
        switch self {
        case .nutrition: ["com.jay.NutritionCoach"]
        case .liquid: ["com.jay.Liquid"]
        case .workout: ["com.jay.Overload", "com.jay.Workout"]
        case .alarm: ["com.jay.SmartAlarm", "com.jay.SmartAlarm.watchkitapp", "com.jay.SmartAlarmSpike", "com.jay.SmartAlarmSpike.watchkitapp"]
        }
    }

    /// Which app wrote a sample, from its bundle ID alone.
    public static func app(forBundleID id: String) -> HealthApp? {
        allCases.first { $0.knownBundleIDs.contains(id) }
    }
}

/// What an app asks Health for, in one place. The system sheet shows exactly these, so keep each list to what the app really uses
/// (App Review 5.1.1(iii)) and keep the Info.plist purpose strings in step with it.
public struct HealthAccess: Hashable, Sendable {
    public var share: Set<HealthDataType>
    public var read: Set<HealthDataType>

    public init(share: Set<HealthDataType> = [], read: Set<HealthDataType> = []) {
        self.share = share
        self.read = read
    }

    /// Everything in either list.
    public var all: Set<HealthDataType> { share.union(read) }

    public func union(_ other: HealthAccess) -> HealthAccess {
        HealthAccess(share: share.union(other.share), read: read.union(other.read))
    }

    /// The starting set for each app, matched to what its code already asks for (Nov 2026). Trim or extend per app.
    public static func standard(for app: HealthApp) -> HealthAccess {
        switch app {
        case .nutrition:
            let dietary: Set<HealthDataType> = .quantities([
                .dietaryEnergy, .protein, .carbohydrates, .fat, .saturatedFat, .fiber, .sugar, .cholesterol,
                .sodium, .potassium, .magnesium, .water, .caffeine,
            ])
            return HealthAccess(
                share: dietary.union([HealthDataType.quantity(.bodyMass)]),
                read: dietary.union(Set<HealthDataType>.quantities([.bodyMass, .bodyFat, .leanBodyMass, .height, .steps, .activeEnergy, .basalEnergy]))
            )
        case .liquid:
            return HealthAccess(
                share: .quantities([.water, .caffeine, .sugar, .sodium, .potassium, .magnesium, .protein, .dietaryEnergy]),
                read: .quantities([.bodyMass, .exerciseTime, .caffeine, .water])
            )
        case .workout:
            return HealthAccess(
                // Active energy only ever comes from a real measurement (a Watch session), never a phone estimate (5.1.3(ii)).
                share: Set<HealthDataType>([.workout]).union(Set<HealthDataType>.quantities([.bodyMass, .activeEnergy])),
                read: Set<HealthDataType>([.workout, .sleep]).union(Set<HealthDataType>.quantities([
                    .activeEnergy, .heartRate, .restingHeartRate, .heartRateVariability, .steps, .bodyMass, .height,
                ]))
            )
        case .alarm:
            // The workout share is only for the overnight session, which is discarded and never saved.
            return HealthAccess(share: [.workout], read: Set<HealthDataType>([.sleep]).union(Set<HealthDataType>.quantities([.heartRate])))
        }
    }
}

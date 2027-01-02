import Foundation
import NutritionCore

/// Everything the widgets show, written by the app into the App Group container and only READ by the widget extension (no HealthKit, no
/// SwiftData queries in the extension). Plain numbers in kilograms and kcal; the widget formats them in your unit.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var updated = Date()
    public var unit = WeightUnit.lb
    // today
    public var eatenKcal = 0.0, eatenProtein = 0.0, eatenCarbs = 0.0, eatenFat = 0.0
    public var targetKcal: Double?, targetProtein: Double?, targetCarbs: Double?, targetFat: Double?
    // trend weight
    public var trendKg: Double?
    public var rateKgPerWeek: Double?
    public var lastWeighIn: Date?
    public var weightSeriesKg: [Double] = []
    // expenditure
    public var expenditureKcal: Double?
    public var expenditureConfidence: String?
    // body composition (percent / kg) with a 90-day change and a short series
    public var bodyFatPercent: Double?
    public var bodyFatChange90d: Double?
    public var bodyFatSeries: [Double] = []
    public var leanKg: Double?
    public var leanChange90dKg: Double?
    public var leanSeries: [Double] = []
    public init() {}

    public static let sample: WidgetSnapshot = {
        var s = WidgetSnapshot()
        s.eatenKcal = 1482; s.eatenProtein = 128; s.eatenCarbs = 136; s.eatenFat = 38
        s.targetKcal = 2500; s.targetProtein = 175; s.targetCarbs = 300; s.targetFat = 64
        s.trendKg = 79.6; s.rateKgPerWeek = -0.45; s.lastWeighIn = .now.addingTimeInterval(-3 * 3600)
        s.weightSeriesKg = (0..<30).map { 82.5 - Double($0) * 0.1 + sin(Double($0) / 3) * 0.15 }
        s.expenditureKcal = 2387; s.expenditureConfidence = "Medium"
        s.bodyFatPercent = 19.7; s.bodyFatChange90d = -1.9; s.bodyFatSeries = (0..<30).map { 21.6 - Double($0) * 0.065 }
        s.leanKg = 64.4; s.leanChange90dKg = -4.1; s.leanSeries = (0..<30).map { 66.2 - Double($0) * 0.06 }
        return s
    }()
}

public enum WidgetKinds {
    public static let rings = "NutritionRings"
    public static let trendWeight = "TrendWeight"
    public static let expenditure = "NutritionExpenditure"
    public static let bodyComposition = "NutritionBody"
    public static let weightAndBody = "NutritionWeightBody"
    /// The quick-log widget: calories left with Log Food and Log Weight buttons.
    public static let quickLog = "NutritionQuickLog"
    public static let all = [rings, trendWeight, expenditure, bodyComposition, weightAndBody, quickLog]
}

/// Control Center (and Lock Screen / Action button) controls. The calories-left control shows a value, so it's reloaded with the widgets.
public enum ControlKinds {
    public static let logFood = "com.jay.NutritionCoach.LogFood"
    public static let logWeight = "com.jay.NutritionCoach.LogWeight"
    public static let caloriesLeft = "com.jay.NutritionCoach.CaloriesLeft"
    public static let withValues = [caloriesLeft]
}

extension WidgetSnapshot {
    /// The snapshot as it reads on `date`: today's eaten totals only describe the day they were written, so on a later day (past midnight,
    /// before the app has run) nothing has been eaten yet. Everything else (weight, targets, expenditure) carries over.
    public func asOf(_ date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        guard !calendar.isDate(updated, inSameDayAs: date) else { return self }
        var s = self
        s.eatenKcal = 0; s.eatenProtein = 0; s.eatenCarbs = 0; s.eatenFat = 0
        return s
    }
    /// Calories left of today's target (negative = over), or nil with no target.
    public func kcalLeft(on date: Date = .now, calendar: Calendar = .current) -> Double? {
        let s = asOf(date, calendar: calendar)
        return s.targetKcal.map { $0 - s.eatenKcal }
    }
}

public enum WidgetSnapshotStore {
    /// Same name on the phone and the watch; each device has its own container.
    public static let appGroup = "group.com.jay.NutritionCoach"
    private static var url: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appendingPathComponent("widget-snapshot.json") }

    public static func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }
    public static func save(_ s: WidgetSnapshot) {
        guard let url, let data = encode(s) else { return }
        try? data.write(to: url, options: .atomic)
    }
    public static func encode(_ s: WidgetSnapshot) -> Data? { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return try? e.encode(s) }
    public static func decode(_ d: Data) -> WidgetSnapshot? { let x = JSONDecoder(); x.dateDecodingStrategy = .secondsSince1970; return try? x.decode(WidgetSnapshot.self, from: d) }
}

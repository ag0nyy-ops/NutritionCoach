import Foundation

/// Calories typed on the watch, for the phone to log.
public struct WatchQuickAdd: Codable, Equatable, Sendable {
    public var kcal: Double
    public var date: Date

    public init(kcal: Double, date: Date) { self.kcal = kcal; self.date = date }

    /// The same limits as the Shortcuts action.
    public var isSensible: Bool { (1...10_000).contains(kcal) }
}

/// WatchConnectivity dictionary keys.
public enum WatchKeys {
    public static let snapshot = "snapshot"
    public static let quickAdd = "quickAdd"
}

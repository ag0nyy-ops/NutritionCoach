import Foundation

/// Which day a food log should show when you come back to it.
///
/// A log left open on yesterday kept adding to yesterday. The rule: once the log has sat idle for 30 minutes, or the calendar day has
/// changed since you last used it, it goes back to today. While you keep using it, a day you picked on purpose stays picked.
/// Used by the meal plates food log (design 3); pure so it can be tested here.
public struct MealPlatesDayRule: Sendable, Equatable {
    public static let defaultIdleLimit: TimeInterval = 30 * 60

    public var idleLimit: TimeInterval
    public init(idleLimit: TimeInterval = MealPlatesDayRule.defaultIdleLimit) { self.idleLimit = idleLimit }

    /// True when the log should start over on today. `lastActive` nil = never used this launch (the log already opens on today).
    public func isStale(lastActive: Date?, now: Date, calendar: Calendar) -> Bool {
        guard let lastActive else { return false }
        if !calendar.isDate(lastActive, inSameDayAs: now) { return true }       // midnight passed (or the clock moved back a day)
        return now.timeIntervalSince(lastActive) >= idleLimit
    }

    /// The start of the day to show: today when stale, else the day already showing.
    public func day(showing shown: Date, lastActive: Date?, now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: isStale(lastActive: lastActive, now: now, calendar: calendar) ? now : shown)
    }
}

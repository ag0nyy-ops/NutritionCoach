import Foundation

/// When a food log that was left open should snap back to today.
///
/// Leaving the log on yesterday (or any past day) and coming back later used to add the next food to that old day. The log counts as
/// stale once it has gone 30 minutes without use, or once the calendar day has changed since it was last used. A stale log reloads to
/// today, so a new entry never lands on yesterday. A fresh log keeps whatever day you were looking at.
public enum TimelineDayReset {
    /// How long the log can sit unused before it reloads to today.
    public static let idleLimit: TimeInterval = 30 * 60

    /// True when the log has sat idle for `idleLimit` or more, or the date changed since `lastActive`.
    /// A clock that moved backwards by the limit or more (time zone or manual change) also counts, so the log never sticks to a day it can't explain.
    /// No `lastActive` (nothing to compare with) is stale too.
    public static func isStale(lastActive: Date?, now: Date, idleLimit: TimeInterval = idleLimit, calendar: Calendar = .current) -> Bool {
        guard let lastActive else { return true }
        if abs(now.timeIntervalSince(lastActive)) >= idleLimit { return true }
        return !calendar.isDate(lastActive, inSameDayAs: now)
    }

    /// The day the log should show now: today when stale, else the day it was showing (as a start of day).
    public static func day(showing: Date, lastActive: Date?, now: Date, idleLimit: TimeInterval = idleLimit, calendar: Calendar = .current) -> Date {
        isStale(lastActive: lastActive, now: now, idleLimit: idleLimit, calendar: calendar)
            ? calendar.startOfDay(for: now)
            : calendar.startOfDay(for: showing)
    }
}

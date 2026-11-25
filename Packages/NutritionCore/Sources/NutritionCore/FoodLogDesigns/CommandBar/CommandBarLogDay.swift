import Foundation

/// Which day the food log should be on when you come back to it.
///
/// A log left open is a log left on its day: open it before bed, pick the phone up at breakfast, and the eggs went on yesterday.
/// So the log goes back to today when it has sat idle for 30 minutes, or when the calendar day changed since you last used it.
/// Inside that window the day you chose stays (going back to yesterday to fix a meal and switching apps for a minute keeps yesterday).
public enum CommandBarLogDay {
    /// How long the log can sit unused before it goes back to today.
    public static let idleLimit: TimeInterval = 30 * 60

    /// - Parameters:
    ///   - shown: the day the log is on now.
    ///   - lastActive: the last time the log was used (typed in, logged to, changed day), nil if never.
    ///   - now: the time it is coming back.
    /// - Returns: the start of the day to show.
    public static func resolve(shown: Date, lastActive: Date?, now: Date, calendar: Calendar = .current) -> Date {
        isStale(lastActive: lastActive, now: now, calendar: calendar) ? calendar.startOfDay(for: now) : calendar.startOfDay(for: shown)
    }

    /// True when the log should drop whatever day it was on and go back to today.
    public static func isStale(lastActive: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let lastActive else { return true }
        if now.timeIntervalSince(lastActive) >= idleLimit { return true }
        return !calendar.isDate(lastActive, inSameDayAs: now)
    }
}

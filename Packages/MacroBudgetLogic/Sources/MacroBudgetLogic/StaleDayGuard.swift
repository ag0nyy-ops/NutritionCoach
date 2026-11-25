import Foundation

/// Decides when the food log stops showing the day you left it on and jumps back to today.
///
/// The bug it fixes: leave the log open on a day overnight (or come back to it hours later) and the next food
/// lands on that old day. The rule: once the log has been idle for 30 minutes, or the calendar day has
/// changed since you last touched it, it reloads to today.
public enum StaleDayGuard {
    /// How long the log can sit untouched before it reloads to today.
    public static let idleLimit: TimeInterval = 30 * 60

    public enum Reason: Equatable, Sendable {
        /// Nothing has been recorded yet (first open this launch).
        case firstOpen
        /// Untouched for `idleLimit` or longer.
        case idle
        /// Midnight passed since the last touch.
        case newDay
    }

    /// Why the log should reset to today, or nil when the day you were on still stands.
    public static func resetReason(lastActive: Date?, now: Date, calendar: Calendar = .current) -> Reason? {
        guard let lastActive else { return .firstOpen }
        if !calendar.isDate(lastActive, inSameDayAs: now) { return .newDay }
        // a clock that moved backwards is not idleness
        if now.timeIntervalSince(lastActive) >= idleLimit { return .idle }
        return nil
    }

    /// The day the log should show now, and why it changed (nil when it is the day it was already on).
    public static func dayToShow(shown: Date, lastActive: Date?, now: Date, calendar: Calendar = .current) -> (day: Date, reason: Reason?) {
        let shownDay = calendar.startOfDay(for: shown)
        guard let reason = resetReason(lastActive: lastActive, now: now, calendar: calendar) else { return (shownDay, nil) }
        let today = calendar.startOfDay(for: now)
        return (today, today == shownDay ? nil : reason)
    }
}

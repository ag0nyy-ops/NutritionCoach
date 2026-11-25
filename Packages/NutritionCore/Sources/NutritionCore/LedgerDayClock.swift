import Foundation

/// Decides which day the ledger food log should be on, so a food logged after the log sat open overnight (or idle for a while)
/// lands on today and not on the day the screen was left on.
///
/// Two rules, checked whenever the log comes back to the foreground, on a once-a-minute tick, and right before anything is logged:
/// - Idle for `idleLimit` (30 minutes) or more: the session is over, back to today.
/// - The calendar day changed while the log was showing "today": back to the new today.
/// A past day you opened on purpose is kept as long as you keep using it (each tap, edit or log counts as activity).
public struct LedgerDayClock: Sendable, Equatable {
    public static let idleLimit: TimeInterval = 30 * 60

    /// Start of the day the log is showing.
    public private(set) var shownDay: Date
    /// The last time the log was used (or was on screen).
    public private(set) var lastActive: Date
    /// Whether `shownDay` was today when `lastActive` was recorded.
    public private(set) var wasOnToday: Bool

    public init(now: Date = .now, calendar: Calendar = .current) {
        shownDay = calendar.startOfDay(for: now); lastActive = now; wasOnToday = true
    }

    /// Records use of the log at `now`.
    public mutating func touch(_ now: Date = .now, calendar: Calendar = .current) {
        lastActive = now
        wasOnToday = calendar.isDate(shownDay, inSameDayAs: now)
    }

    /// You picked a day (the arrows, or "today").
    public mutating func show(_ day: Date, now: Date = .now, calendar: Calendar = .current) {
        shownDay = calendar.startOfDay(for: day)
        touch(now, calendar: calendar)
    }

    /// True when the log should jump back to today at `now`.
    public func isStale(at now: Date, calendar: Calendar = .current) -> Bool {
        Self.isStale(shownDay: shownDay, lastActive: lastActive, wasOnToday: wasOnToday, now: now, calendar: calendar)
    }

    public static func isStale(shownDay: Date, lastActive: Date, wasOnToday: Bool, now: Date, calendar: Calendar = .current) -> Bool {
        if calendar.isDate(shownDay, inSameDayAs: now) { return false }                // already on today: nothing to move
        if now.timeIntervalSince(lastActive) >= idleLimit { return true }              // the session ran out
        return wasOnToday && !calendar.isDate(lastActive, inSameDayAs: now)            // midnight passed while it showed "today"
    }

    /// The day to log to at `now`: moves to today first when the log is stale. Returns true when it moved.
    @discardableResult
    public mutating func refresh(_ now: Date = .now, calendar: Calendar = .current) -> Bool {
        let moved = isStale(at: now, calendar: calendar)
        if moved { shownDay = calendar.startOfDay(for: now) }
        touch(now, calendar: calendar)
        return moved
    }

    /// Like `refresh`, but only checks; for the background tick, which must not count as use.
    @discardableResult
    public mutating func refreshWithoutTouch(_ now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard isStale(at: now, calendar: calendar) else { return false }
        shownDay = calendar.startOfDay(for: now)
        touch(now, calendar: calendar)
        return true
    }
}

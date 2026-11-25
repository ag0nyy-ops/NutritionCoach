import Foundation

/// Keeps the Food tab on the right day, on top of `StaleDayGuard`.
///
/// Two things the guard alone gets wrong: the first look of a launch (nothing to compare with, so nothing should move), and a day that
/// something else picked on purpose, like Search's "show in log". Both count as using the log, never as a reason to jump back to today.
public struct LogDaySession: Equatable, Sendable {
    /// What a check decided.
    public struct Check: Equatable, Sendable {
        /// The day the log should show.
        public var day: Date
        /// Set when the log moved itself to today, so the screen can say so and offer the way back.
        public var jumped: StaleDayGuard.Reason?
        /// The log sat idle (or a day turned) since it was last used: start the session over (meal picked by the time of day, no half-typed search).
        public var fresh: Bool
    }

    public private(set) var lastActive: Date?
    public private(set) var lastSeenDay: Date?

    public init() {}

    /// The log was used just now, on `day`.
    public mutating func touch(day: Date, now: Date, calendar: Calendar = .current) {
        lastActive = now
        lastSeenDay = calendar.startOfDay(for: day)
    }

    /// Run when the log appears, when the app comes back, before every log, and on a timer while it's on screen. The timer passes
    /// `use: false`, so a screen left open on the counter never keeps an old day alive.
    public mutating func check(day: Date, now: Date, use: Bool = true, calendar: Calendar = .current) -> Check {
        let shown = calendar.startOfDay(for: day)
        guard let active = lastActive, let seen = lastSeenDay, calendar.isDate(seen, inSameDayAs: shown) else {
            touch(day: shown, now: now, calendar: calendar)
            return Check(day: shown, jumped: nil, fresh: false)
        }
        let fresh = StaleDayGuard.resetReason(lastActive: active, now: now, calendar: calendar) != nil
        let r = StaleDayGuard.dayToShow(shown: shown, lastActive: active, now: now, calendar: calendar)
        if use || fresh { touch(day: r.day, now: now, calendar: calendar) } else { lastSeenDay = r.day }
        return Check(day: r.day, jumped: r.reason, fresh: fresh)
    }
}

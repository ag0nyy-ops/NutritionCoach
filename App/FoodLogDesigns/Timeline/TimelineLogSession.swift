import SwiftUI
import NutritionCore

/// Keeps the timeline log on the right day.
///
/// The day itself lives on `AppRouter.logDay` (Add Food, the scanner and Search all log to it). This only decides when that day has gone
/// stale: 30 minutes without using the log, or a new calendar day, sends it back to today (`TimelineDayReset`). Everything here is local to
/// the timeline design; no shared code changes.
@MainActor @Observable final class TimelineLogSession {
    /// The last time the log was used: opened, scrolled to, navigated, typed in, or logged to.
    private(set) var lastActive: Date?
    /// The day the log showed when it was last used. If `logDay` is different when it comes back, something else moved it on purpose
    /// (Search's "show in log"), and that counts as using it.
    private var lastSeenDay: Date?
    /// Goes up each time a stale log is reset, so the view can clear what was half typed and jump to the bottom.
    private(set) var resets = 0

    /// Marks the log as in use right now.
    func touch(_ router: AppRouter, now: Date = .now) {
        lastActive = now
        lastSeenDay = router.logDay
    }

    /// Run when the log appears, when the app comes back, before every log, and once a minute while it is on screen (`touch: false` there,
    /// so looking at the screen alone never keeps an old day alive).
    func refresh(_ router: AppRouter, now: Date = .now, touch: Bool = true, calendar: Calendar = .current) {
        if let seen = lastSeenDay, !calendar.isDate(seen, inSameDayAs: router.logDay) { lastActive = now }
        // A first look has nothing to compare with: the router starts on today, or was just sent to a day on purpose.
        if lastActive != nil, TimelineDayReset.isStale(lastActive: lastActive, now: now, calendar: calendar) {
            let today = calendar.startOfDay(for: now)
            if router.logDay != today { router.logDay = today }
            resets += 1
            lastActive = now
        }
        if touch || lastActive == nil { lastActive = now }
        lastSeenDay = router.logDay
    }
}

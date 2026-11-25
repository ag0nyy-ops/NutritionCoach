import Foundation
import NutritionCore

/// Remembers when the meal plates log was last used and applies `MealPlatesDayRule`: idle 30 minutes or a new calendar day = back to today.
/// Every use (a log, a move, an edit, switching day, leaving the page or the app) counts as activity.
@MainActor @Observable final class PlatesSession {
    @ObservationIgnored private(set) var lastActive: Date?
    let rule: MealPlatesDayRule

    init(rule: MealPlatesDayRule = MealPlatesDayRule()) { self.rule = rule }

    /// The day the log should be on now, given the day it is showing. Counts as activity.
    func resolve(showing day: Date, now: Date = .now, calendar: Calendar = .current) -> Date {
        let d = rule.day(showing: day, lastActive: lastActive, now: now, calendar: calendar)
        lastActive = now
        return d
    }

    func touch(_ now: Date = .now) { lastActive = now }
}

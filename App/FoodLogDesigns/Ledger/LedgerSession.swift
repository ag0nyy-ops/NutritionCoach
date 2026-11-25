import SwiftUI
import NutritionCore

/// Owns which day the ledger is on and applies the 30-minute / new-day rule (`LedgerDayClock`, unit-tested in NutritionCore):
/// on return to the foreground, on a once-a-minute tick, and right before anything is logged.
@MainActor @Observable final class LedgerSession {
    /// Not observed: touching it on every keystroke must not redraw the page. `day` is the observed copy.
    @ObservationIgnored private var clock: LedgerDayClock
    /// The day the ledger is showing (start of day).
    private(set) var day: Date
    /// One line shown inline at the top of the ledger after the day was moved back to today.
    var notice: String?
    private let calendar: Calendar

    init(now: Date = .now, calendar: Calendar = .current) {
        self.calendar = calendar
        clock = LedgerDayClock(now: now, calendar: calendar)
        day = clock.shownDay
    }

    var isToday: Bool { calendar.isDateInToday(day) }

    private func sync() { if day != clock.shownDay { day = clock.shownDay } }
    private static let movedNote = "Moved to today. The log was idle or the day changed."

    /// The day a new entry should go to. Checks the clock first, so a log left open overnight writes to today.
    func dayForLogging(now: Date = .now) -> Date {
        if clock.refresh(now, calendar: calendar) { notice = Self.movedNote; sync() }
        return clock.shownDay
    }

    /// Any tap, edit or keystroke in the ledger.
    func touch(now: Date = .now) { clock.touch(now, calendar: calendar) }

    func show(_ day: Date, now: Date = .now) { clock.show(day, now: now, calendar: calendar); notice = nil; sync() }
    func step(_ days: Int) { show(calendar.date(byAdding: .day, value: days, to: clock.shownDay) ?? clock.shownDay) }
    func goToday() { show(.now) }

    func scenePhaseChanged(to phase: ScenePhase, now: Date = .now) {
        switch phase {
        case .active:
            if clock.refresh(now, calendar: calendar) { notice = Self.movedNote; sync() }
        case .background:
            clock.touch(now, calendar: calendar)                 // remembers when you left (not on .inactive: that also fires on the way back)
        default: break
        }
    }

    /// The once-a-minute check while the screen stays open. Doesn't count as use.
    func tick(now: Date = .now) {
        if clock.refreshWithoutTouch(now, calendar: calendar) { notice = Self.movedNote; sync() }
    }
}

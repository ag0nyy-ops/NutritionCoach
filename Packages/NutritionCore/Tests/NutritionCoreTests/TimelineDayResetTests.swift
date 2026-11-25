import XCTest
@testable import NutritionCore

/// The food log's stale-day rule: after 30 idle minutes, or once the date changes, it reloads to today.
final class TimelineDayResetTests: XCTestCase {
    private let chicago: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }()

    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        chicago.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    private func start(_ y: Int, _ m: Int, _ d: Int) -> Date { chicago.startOfDay(for: at(y, m, d, 12)) }

    func testFreshLogKeepsThePastDayYouAreLookingAt() {
        let yesterday = start(2026, 11, 24)
        let shown = TimelineDayReset.day(showing: yesterday, lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 29), calendar: chicago)
        XCTAssertEqual(shown, yesterday)
        XCTAssertFalse(TimelineDayReset.isStale(lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 29), calendar: chicago))
    }

    func testThirtyIdleMinutesReloadsToToday() {
        let shown = TimelineDayReset.day(showing: start(2026, 11, 24), lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 30), calendar: chicago)
        XCTAssertEqual(shown, start(2026, 11, 25))
    }

    func testHoursIdleReloadsToToday() {
        let shown = TimelineDayReset.day(showing: start(2026, 11, 20), lastActive: at(2026, 11, 25, 7, 0), now: at(2026, 11, 25, 13, 45), calendar: chicago)
        XCTAssertEqual(shown, start(2026, 11, 25))
    }

    /// The bug that started this: the log left open last night, used again a few minutes after midnight.
    func testMidnightRolloverReloadsEvenWhenRecent() {
        let lastNight = at(2026, 11, 24, 23, 55)
        let justAfter = at(2026, 11, 25, 0, 5)
        XCTAssertTrue(TimelineDayReset.isStale(lastActive: lastNight, now: justAfter, calendar: chicago))
        XCTAssertEqual(TimelineDayReset.day(showing: start(2026, 11, 24), lastActive: lastNight, now: justAfter, calendar: chicago), start(2026, 11, 25))
    }

    func testOpenedOnlyMinutesAgoAfterMidnightKeepsYesterdayOnPurpose() {
        // you went back to yesterday at 00:02 to add a late snack; at 00:10 it is still yesterday
        let shown = TimelineDayReset.day(showing: start(2026, 11, 24), lastActive: at(2026, 11, 25, 0, 2), now: at(2026, 11, 25, 0, 10), calendar: chicago)
        XCTAssertEqual(shown, start(2026, 11, 24))
    }

    func testNoLastActiveIsStale() {
        XCTAssertTrue(TimelineDayReset.isStale(lastActive: nil, now: at(2026, 11, 25, 9), calendar: chicago))
        XCTAssertEqual(TimelineDayReset.day(showing: start(2026, 11, 1), lastActive: nil, now: at(2026, 11, 25, 9), calendar: chicago), start(2026, 11, 25))
    }

    func testClockMovedBackwardsPastTheLimitIsStale() {
        XCTAssertTrue(TimelineDayReset.isStale(lastActive: at(2026, 11, 25, 10, 0), now: at(2026, 11, 25, 9, 20), calendar: chicago))
    }

    func testShownDayIsAlwaysAStartOfDay() {
        let shown = TimelineDayReset.day(showing: at(2026, 11, 25, 15, 40), lastActive: at(2026, 11, 25, 15, 39), now: at(2026, 11, 25, 15, 41), calendar: chicago)
        XCTAssertEqual(shown, start(2026, 11, 25))
    }

    func testCustomIdleLimit() {
        XCTAssertTrue(TimelineDayReset.isStale(lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 5), idleLimit: 5 * 60, calendar: chicago))
        XCTAssertFalse(TimelineDayReset.isStale(lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 4), idleLimit: 5 * 60, calendar: chicago))
    }
}

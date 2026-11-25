import XCTest
@testable import MacroBudgetLogic

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Chicago")!
    return c
}()
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
}

final class LogDaySessionTests: XCTestCase {
    func test_firstLook_keepsTheDayItWasGiven() {
        // Search sent the log to yesterday before the Food tab was ever opened: that's on purpose
        var s = LogDaySession()
        let c = s.check(day: at(23, 0), now: at(24, 9), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(23, 0)))
        XCTAssertNil(c.jumped)
        XCTAssertFalse(c.fresh)
    }

    func test_shortBreakOnAPastDay_staysThere() {
        var s = LogDaySession()
        s.touch(day: at(23, 0), now: at(24, 12), calendar: cal)
        let c = s.check(day: at(23, 0), now: at(24, 12, 20), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(23, 0)))
        XCTAssertNil(c.jumped)
        XCTAssertFalse(c.fresh)
    }

    func test_idleOnAPastDay_jumpsToToday() {
        var s = LogDaySession()
        s.touch(day: at(23, 0), now: at(24, 12), calendar: cal)
        let c = s.check(day: at(23, 0), now: at(24, 12, 30), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(24, 0)))
        XCTAssertEqual(c.jumped, .idle)
        XCTAssertTrue(c.fresh)
    }

    func test_midnightPassed_jumpsToTheNewDay() {
        var s = LogDaySession()
        s.touch(day: at(23, 0), now: at(23, 23, 50), calendar: cal)
        let c = s.check(day: at(23, 0), now: at(24, 0, 5), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(24, 0)))
        XCTAssertEqual(c.jumped, .newDay)
        XCTAssertTrue(c.fresh)
    }

    func test_idleOnToday_staysButStartsFresh() {
        var s = LogDaySession()
        s.touch(day: at(24, 0), now: at(24, 8), calendar: cal)
        let c = s.check(day: at(24, 0), now: at(24, 13), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(24, 0)))
        XCTAssertNil(c.jumped, "nothing moved, so there's nothing to say")
        XCTAssertTrue(c.fresh, "the meal should follow the time of day again")
    }

    func test_dayMovedBySomethingElse_countsAsUse() {
        // idle for hours, then Search's "show in log" picks Nov 20: the log goes there, not back to today
        var s = LogDaySession()
        s.touch(day: at(24, 0), now: at(24, 8), calendar: cal)
        let c = s.check(day: at(20, 0), now: at(24, 15), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(20, 0)))
        XCTAssertNil(c.jumped)
        XCTAssertFalse(c.fresh)
    }

    func test_checkCountsAsUse() {
        var s = LogDaySession()
        s.touch(day: at(23, 0), now: at(24, 12), calendar: cal)
        _ = s.check(day: at(23, 0), now: at(24, 12, 25), calendar: cal)
        let c = s.check(day: at(23, 0), now: at(24, 12, 50), calendar: cal)
        XCTAssertEqual(c.day, cal.startOfDay(for: at(23, 0)), "25 minutes since the last check, not 50 since the touch")
    }

    func test_timerCheck_doesNotKeepAnOldDayAlive() {
        var s = LogDaySession()
        s.touch(day: at(23, 0), now: at(24, 12), calendar: cal)
        for minute in stride(from: 1, through: 29, by: 1) {
            XCTAssertNil(s.check(day: at(23, 0), now: at(24, 12, minute), use: false, calendar: cal).jumped)
        }
        let c = s.check(day: at(23, 0), now: at(24, 12, 30), use: false, calendar: cal)
        XCTAssertEqual(c.jumped, .idle)
    }
}

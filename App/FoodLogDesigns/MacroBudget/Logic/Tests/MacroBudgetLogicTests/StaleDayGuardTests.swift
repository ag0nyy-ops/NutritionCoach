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

final class StaleDayGuardTests: XCTestCase {
    func test_noRecordedActivity_opensToday() {
        let r = StaleDayGuard.dayToShow(shown: at(23, 0), lastActive: nil, now: at(24, 9), calendar: cal)
        XCTAssertEqual(r.day, cal.startOfDay(for: at(24, 9)))
        XCTAssertEqual(r.reason, .firstOpen)
    }

    func test_back_within29Minutes_keepsTheDayYouPicked() {
        // you went back to yesterday on purpose to fix a meal: a short break doesn't throw you off it
        let r = StaleDayGuard.dayToShow(shown: at(23, 0), lastActive: at(24, 12, 0), now: at(24, 12, 29), calendar: cal)
        XCTAssertEqual(r.day, cal.startOfDay(for: at(23, 0)))
        XCTAssertNil(r.reason)
    }

    func test_idle30Minutes_reloadsToToday() {
        let r = StaleDayGuard.dayToShow(shown: at(23, 0), lastActive: at(24, 12, 0), now: at(24, 12, 30), calendar: cal)
        XCTAssertEqual(r.day, cal.startOfDay(for: at(24, 0)))
        XCTAssertEqual(r.reason, .idle)
    }

    func test_logLeftOpenOvernight_newEntryGoesToTheNewDay() {
        // the bug: log open on the 24th at 11:55 pm, back at 12:05 am -> must show the 25th, not the 24th
        let r = StaleDayGuard.dayToShow(shown: at(24, 0), lastActive: at(24, 23, 55), now: at(25, 0, 5), calendar: cal)
        XCTAssertEqual(r.day, cal.startOfDay(for: at(25, 0)))
        XCTAssertEqual(r.reason, .newDay)
    }

    func test_alreadyOnToday_idle_resetsQuietly() {
        // idle long enough, but you're already on today: same day, nothing to announce
        let r = StaleDayGuard.dayToShow(shown: at(24, 8), lastActive: at(24, 8), now: at(24, 15), calendar: cal)
        XCTAssertEqual(r.day, cal.startOfDay(for: at(24, 8)))
        XCTAssertNil(r.reason)
    }

    func test_clockMovedBackwards_isNotIdle() {
        XCTAssertNil(StaleDayGuard.resetReason(lastActive: at(24, 12, 30), now: at(24, 12, 0), calendar: cal))
    }

    func test_idleLimitIsThirtyMinutes() {
        XCTAssertEqual(StaleDayGuard.idleLimit, 1800)
    }
}

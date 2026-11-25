import XCTest
@testable import NutritionCore

final class LedgerDayClockTests: XCTestCase {
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Chicago")!; return c }()
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func test_leftOpenOvernight_logsToTheNewDay() {
        var clock = LedgerDayClock(now: at(24, 23, 50), calendar: cal)          // log open on the 24th, last used 11:50 pm
        XCTAssertTrue(clock.refresh(at(25, 7, 30), calendar: cal))
        XCTAssertEqual(clock.shownDay, at(25, 0))
    }

    func test_midnightPassesWithinThirtyMinutes_stillMovesToToday() {
        var clock = LedgerDayClock(now: at(24, 23, 55), calendar: cal)
        XCTAssertTrue(clock.refresh(at(25, 0, 5), calendar: cal))               // 10 minutes later, but a new day
        XCTAssertEqual(clock.shownDay, at(25, 0))
    }

    func test_idleThirtyMinutesOnAPastDay_goesBackToToday() {
        var clock = LedgerDayClock(now: at(25, 9), calendar: cal)
        clock.show(at(23, 12), now: at(25, 9), calendar: cal)                   // looking at the 23rd on purpose
        XCTAssertFalse(clock.isStale(at: at(25, 9, 29), calendar: cal))
        XCTAssertTrue(clock.isStale(at: at(25, 9, 30), calendar: cal))          // exactly 30 minutes counts
        clock.refresh(at(25, 9, 45), calendar: cal)
        XCTAssertEqual(clock.shownDay, at(25, 0))
    }

    func test_activeOnAPastDay_keepsThatDay() {
        var clock = LedgerDayClock(now: at(25, 9), calendar: cal)
        clock.show(at(24, 0), now: at(25, 9), calendar: cal)
        for m in stride(from: 10, through: 80, by: 10) {                        // used every 10 minutes for over an hour
            XCTAssertFalse(clock.refresh(at(25, 9, 0).addingTimeInterval(Double(m) * 60), calendar: cal))
        }
        XCTAssertEqual(clock.shownDay, at(24, 0))
    }

    func test_pastDayAcrossMidnight_keptWhileInUse() {
        var clock = LedgerDayClock(now: at(24, 23, 50), calendar: cal)
        clock.show(at(22, 0), now: at(24, 23, 50), calendar: cal)               // backfilling the 22nd at 11:50 pm
        XCTAssertFalse(clock.refresh(at(25, 0, 5), calendar: cal))              // still backfilling 15 minutes later
        XCTAssertEqual(clock.shownDay, at(22, 0))
    }

    func test_today_neverStale() {
        let clock = LedgerDayClock(now: at(25, 8), calendar: cal)
        XCTAssertFalse(clock.isStale(at: at(25, 22), calendar: cal))            // hours later, same day
    }

    func test_tickDoesNotCountAsUse() {
        var clock = LedgerDayClock(now: at(25, 9), calendar: cal)
        clock.show(at(24, 0), now: at(25, 9), calendar: cal)
        XCTAssertFalse(clock.refreshWithoutTouch(at(25, 9, 20), calendar: cal))
        XCTAssertEqual(clock.lastActive, at(25, 9))                             // the tick left the clock alone
        XCTAssertTrue(clock.refreshWithoutTouch(at(25, 9, 31), calendar: cal))
        XCTAssertEqual(clock.shownDay, at(25, 0))
    }
}

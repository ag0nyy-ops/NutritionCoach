import XCTest
@testable import NutritionCore

final class MealPlatesDayRuleTests: XCTestCase {
    private let rule = MealPlatesDayRule()
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }()

    private func at(_ d: Int, _ h: Int, _ m: Int = 0, month: Int = 11) -> Date {
        cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: h, minute: m))!
    }
    private func day(_ d: Int, month: Int = 11) -> Date { cal.startOfDay(for: at(d, 12, month: month)) }

    func test_neverUsedIsNotStale() {
        XCTAssertFalse(rule.isStale(lastActive: nil, now: at(24, 9), calendar: cal))
        XCTAssertEqual(rule.day(showing: day(24), lastActive: nil, now: at(24, 9), calendar: cal), day(24))
    }

    func test_underThirtyMinutesKeepsThePickedDay() {
        // browsed back to yesterday 29 minutes ago to add something you forgot: it stays on yesterday
        let shown = rule.day(showing: day(23), lastActive: at(24, 9, 0), now: at(24, 9, 29), calendar: cal)
        XCTAssertEqual(shown, day(23))
    }

    func test_thirtyMinutesIdleGoesBackToToday() {
        XCTAssertTrue(rule.isStale(lastActive: at(24, 9, 0), now: at(24, 9, 30), calendar: cal))
        XCTAssertEqual(rule.day(showing: day(23), lastActive: at(24, 9, 0), now: at(24, 9, 30), calendar: cal), day(24))
        XCTAssertEqual(rule.day(showing: day(23), lastActive: at(24, 8, 0), now: at(24, 18, 0), calendar: cal), day(24))
    }

    func test_newDayResetsEvenWithinThirtyMinutes() {
        // log left on "today" at 11:55 PM, back at 12:05 AM: the new entry must land on the new day
        let last = at(24, 23, 55), now = at(25, 0, 5)
        XCTAssertTrue(rule.isStale(lastActive: last, now: now, calendar: cal))
        XCTAssertEqual(rule.day(showing: day(24), lastActive: last, now: now, calendar: cal), day(25))
    }

    func test_leftOpenOvernight() {
        XCTAssertEqual(rule.day(showing: day(24), lastActive: at(24, 21, 40), now: at(25, 7, 10), calendar: cal), day(25))
    }

    func test_acrossAMonthEnd() {
        XCTAssertEqual(rule.day(showing: day(30), lastActive: at(30, 22, 0), now: at(1, 8, 0, month: 12), calendar: cal), day(1, month: 12))
    }

    func test_clockMovedBackSameDayIsNotStale() {
        XCTAssertFalse(rule.isStale(lastActive: at(24, 10, 0), now: at(24, 9, 50), calendar: cal))
    }

    func test_customIdleLimit() {
        let short = MealPlatesDayRule(idleLimit: 5 * 60)
        XCTAssertTrue(short.isStale(lastActive: at(24, 9, 0), now: at(24, 9, 5), calendar: cal))
        XCTAssertFalse(short.isStale(lastActive: at(24, 9, 0), now: at(24, 9, 4), calendar: cal))
    }

    func test_dayIsAlwaysStartOfDay() {
        let shown = rule.day(showing: at(23, 15, 42), lastActive: at(24, 9, 0), now: at(24, 9, 10), calendar: cal)
        XCTAssertEqual(shown, day(23))
    }

    // Every add path (the food log, Summary's +, the Add Food sheet, Search) asks the same question right before it logs.
    // Simulated here as the sequence AppRouter.freshLogDay / touchLogDay goes through.
    private struct Router {
        var logDay: Date
        var lastActive: Date?
        let cal: Calendar
        mutating func fresh(_ now: Date) -> Date {
            logDay = MealPlatesDayRule().day(showing: logDay, lastActive: lastActive, now: now, calendar: cal)
            lastActive = now
            return logDay
        }
        mutating func pick(_ day: Date, _ now: Date) { logDay = cal.startOfDay(for: day); lastActive = now }
    }

    func test_summaryPlusNextMorningLogsToday() {
        // food log left on Nov 24 at night; next morning Summary's + opens Add Food
        var r = Router(logDay: day(24), lastActive: at(24, 21, 30), cal: cal)
        XCTAssertEqual(r.fresh(at(25, 7, 45)), day(25))
    }

    func test_pickedPastDayStaysForAQuickAdd() {
        // a past meal picked from Search, then + a few minutes later: still the picked day, on purpose
        var r = Router(logDay: day(25), lastActive: at(25, 12, 0), cal: cal)
        r.pick(day(23), at(25, 12, 1))
        XCTAssertEqual(r.fresh(at(25, 12, 6)), day(23))
        XCTAssertEqual(r.fresh(at(25, 12, 20)), day(23))          // each add counts as use
    }

    func test_pickedPastDayExpiresAfterThirtyIdleMinutes() {
        var r = Router(logDay: day(25), lastActive: at(25, 12, 0), cal: cal)
        r.pick(day(23), at(25, 12, 1))
        XCTAssertEqual(r.fresh(at(25, 12, 31)), day(25))
    }
}

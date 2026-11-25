import XCTest
@testable import NutritionCore

/// Food log design 2 (command bar): the stale-day rule and the one-line grammar.
final class CommandBarLogDayTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Chicago")!; return c
    }()
    private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func test_leftOpenOvernight_goesToToday() {
        let shown = cal.startOfDay(for: at(2026, 11, 24, 12))
        let day = CommandBarLogDay.resolve(shown: shown, lastActive: at(2026, 11, 24, 22, 40), now: at(2026, 11, 25, 7, 5), calendar: cal)
        XCTAssertEqual(day, cal.startOfDay(for: at(2026, 11, 25, 7)))
    }

    func test_midnightPassesInsideTheWindow_stillGoesToToday() {
        // used at 11:50 pm, back at 12:10 am: only 20 minutes, but it's a new day
        let shown = cal.startOfDay(for: at(2026, 11, 24, 23))
        let day = CommandBarLogDay.resolve(shown: shown, lastActive: at(2026, 11, 24, 23, 50), now: at(2026, 11, 25, 0, 10), calendar: cal)
        XCTAssertEqual(day, cal.startOfDay(for: at(2026, 11, 25, 0, 10)))
    }

    func test_thirtyIdleMinutes_sameDay_dropsAPastDayYouPicked() {
        let yesterday = cal.startOfDay(for: at(2026, 11, 24, 12))
        let day = CommandBarLogDay.resolve(shown: yesterday, lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 30), calendar: cal)
        XCTAssertEqual(day, cal.startOfDay(for: at(2026, 11, 25, 9)))
    }

    func test_shortBreak_keepsTheDayYouPicked() {
        let yesterday = cal.startOfDay(for: at(2026, 11, 24, 12))
        let day = CommandBarLogDay.resolve(shown: yesterday, lastActive: at(2026, 11, 25, 9, 0), now: at(2026, 11, 25, 9, 29), calendar: cal)
        XCTAssertEqual(day, yesterday)
    }

    func test_neverUsed_isToday() {
        XCTAssertTrue(CommandBarLogDay.isStale(lastActive: nil, now: at(2026, 11, 25, 9), calendar: cal))
        XCTAssertEqual(CommandBarLogDay.resolve(shown: at(2026, 1, 1, 0), lastActive: nil, now: at(2026, 11, 25, 9), calendar: cal),
                       cal.startOfDay(for: at(2026, 11, 25, 9)))
    }

    func test_exactlyThirtyMinutes_isStale_justUnderIsNot() {
        let last = at(2026, 11, 25, 12)
        XCTAssertTrue(CommandBarLogDay.isStale(lastActive: last, now: last.addingTimeInterval(30 * 60), calendar: cal))
        XCTAssertFalse(CommandBarLogDay.isStale(lastActive: last, now: last.addingTimeInterval(30 * 60 - 1), calendar: cal))
    }

    func test_returnsStartOfDay_notTheTime() {
        let day = CommandBarLogDay.resolve(shown: at(2026, 11, 25, 15, 42), lastActive: at(2026, 11, 25, 15, 40), now: at(2026, 11, 25, 15, 45), calendar: cal)
        XCTAssertEqual(day, cal.startOfDay(for: at(2026, 11, 25, 15)))
    }
}

final class CommandBarParserTests: XCTestCase {
    func test_twoFoods() {
        let l = CommandBarParser.parse("2 eggs and toast")
        XCTAssertEqual(l.items, [ParsedFoodItem(query: "eggs", quantity: 2), ParsedFoodItem(query: "toast", quantity: 1)])
        XCTAssertNil(l.quickAdd); XCTAssertNil(l.meal)
    }

    func test_quantityAfterTheFood() {
        XCTAssertEqual(CommandBarParser.parse("chipotle bowl 1.5").items, [ParsedFoodItem(query: "chipotle bowl", quantity: 1.5)])
        XCTAssertEqual(CommandBarParser.parse("big mac x2").items, [ParsedFoodItem(query: "big mac", quantity: 2)])
        XCTAssertEqual(CommandBarParser.parse("2x hash brown").items, [ParsedFoodItem(query: "hash brown", quantity: 2)])
        XCTAssertEqual(CommandBarParser.parse("pizza 1/2").items, [ParsedFoodItem(query: "pizza", quantity: 0.5)])
    }

    func test_meal() {
        XCTAssertEqual(CommandBarParser.parse("lunch: turkey sandwich").meal, "lunch")
        XCTAssertEqual(CommandBarParser.parse("lunch: turkey sandwich").items.map(\.query), ["turkey sandwich"])
        XCTAssertEqual(CommandBarParser.parse("@dinner salmon").meal, "dinner")
        XCTAssertEqual(CommandBarParser.parse("yogurt for a snack").meal, "snacks")
        XCTAssertEqual(CommandBarParser.parse("yogurt for a snack").items.map(\.query), ["yogurt"])
    }

    func test_mealWordInsideAFoodName_isTheFood() {
        let l = CommandBarParser.parse("breakfast burrito")
        XCTAssertNil(l.meal)
        XCTAssertEqual(l.items.map(\.query), ["breakfast burrito"])
    }

    func test_quickAdd() {
        XCTAssertEqual(CommandBarParser.parse("500 kcal").quickAdd, Nutrition(kcal: 500, protein: 0, carbs: 0, fat: 0))
        XCTAssertEqual(CommandBarParser.parse("500 kcal").items, [])
        XCTAssertEqual(CommandBarParser.parse("450 cal 30p 50c 12f").quickAdd, Nutrition(kcal: 450, protein: 30, carbs: 50, fat: 12))
        // macros alone: calories from 4/4/9
        XCTAssertEqual(CommandBarParser.parse("30p 40c 10f").quickAdd, Nutrition(kcal: 370, protein: 30, carbs: 40, fat: 10))
    }

    func test_quickAddNextToAFood() {
        let l = CommandBarParser.parse("500 kcal and 2 eggs")
        XCTAssertEqual(l.quickAdd?.kcal, 500)
        XCTAssertEqual(l.items, [ParsedFoodItem(query: "eggs", quantity: 2)])
    }

    func test_cupsAreNotCarbs() {
        let l = CommandBarParser.parse("2c rice")
        XCTAssertNil(l.quickAdd)
        XCTAssertEqual(l.items, [ParsedFoodItem(query: "rice", quantity: 2, unit: .cup)])
    }
}

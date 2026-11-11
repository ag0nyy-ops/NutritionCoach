import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

@MainActor final class ModelsTests: XCTestCase {
    func test_schemaOpensAndRoundTrips() throws {
        let c = try SharedStore.makeContainer(inMemory: true)
        let ctx = c.mainContext
        let rice = FoodItem(name: "Rice", per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3))
        ctx.insert(rice)
        ctx.insert(LogEntry(food: rice, grams: 300, meal: .lunch))
        ctx.insert(WeightEntry(date: .now, kg: 84))
        try ctx.save()
        let logs = try ctx.fetch(FetchDescriptor<LogEntry>())
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs[0].nutrition.kcal, 390, accuracy: 1e-9)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeightEntry>()).count, 1)
    }

    func test_recipePer100gUsesCookedWeight() {
        let r = Recipe(name: "Mactein", ingredients: [
            RecipeIngredient(foodID: UUID(), name: "a", grams: 200, total: Nutrition(kcal: 400, protein: 40, carbs: 0, fat: 10)),
            RecipeIngredient(foodID: UUID(), name: "b", grams: 100, total: Nutrition(kcal: 200, protein: 0, carbs: 50, fat: 0)),
        ], cookedGrams: 300)
        XCTAssertEqual(r.per100g.kcal, 200, accuracy: 1e-9)
        XCTAssertEqual(r.per100g.protein, 40.0 / 3, accuracy: 1e-9)
    }

    func test_manualWeightLogWithoutHealth() async throws {
        let container = try SharedStore.makeContainer(inMemory: true) // keep alive: the context doesn't retain it
        let ctx = container.mainContext
        let e = await WeightLog.add(kg: 80, context: ctx, health: nil)
        XCTAssertNil(e.healthKitUUID)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeightEntry>()).count, 1)
        withExtendedLifetime(container) {}
    }
}

final class ExpenditureBuilderTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)
    private func d(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: cal.date(from: DateComponents(year: 2026, month: 10, day: 1))!)! }

    func test_groupsEntriesPerDayAndSplitsImported() {
        let days = ExpenditureBuilder.dayIntakes(entries: [(d(0), 500, false), (d(0), 700, true), (d(1), 300, true)], completeDays: [d(0)], calendar: cal)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].kcal, 1200); XCTAssertEqual(days[0].importedKcal, 700); XCTAssertEqual(days[0].entries, 2); XCTAssertTrue(days[0].markedComplete)
        XCTAssertFalse(days[1].markedComplete)
    }

    func test_dayMarkedCompleteWithNoEntriesStillAppears() {
        let days = ExpenditureBuilder.dayIntakes(entries: [], completeDays: [d(3)], calendar: cal)
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].kcal, 0)
        XCTAssertEqual(Completeness.verdict(days[0], usualKcal: 2000), .incomplete(.tooLow))     // the "logged 0 by mistake" case
    }

    func test_compositionNeedsABodyFatReadingAndTrendWeight() {
        let trend = (0..<5).map { TrendPoint(day: d($0), scaleKg: 80, trendKg: 80) }
        let pts = ExpenditureBuilder.composition(bodyFat: [WeighIn(date: d(1), kg: 20), WeighIn(date: d(40), kg: 20)], lean: [WeighIn(date: d(1), kg: 63)], trend: trend, calendar: cal)
        XCTAssertEqual(pts.count, 1)                                // the day-40 reading has no trend weight
        XCTAssertEqual(pts[0].fatKg, 16, accuracy: 1e-9)
        XCTAssertEqual(pts[0].leanKg, 63, accuracy: 1e-9)           // the lean-mass reading is preferred
    }

    func test_snapshotRunsEndToEnd() {
        var days: [DayIntake] = [], ws: [WeighIn] = []
        for i in 0..<60 {
            days.append(DayIntake(day: d(i), kcal: 2000, entries: 5, markedComplete: true))
            ws.append(WeighIn(date: d(i).addingTimeInterval(7 * 3600), kg: 90 - 0.078 * Double(i)))       // 600 kcal/day deficit
        }
        let snap = ExpenditureBuilder.snapshot(ExpenditureSource(days: days, weighIns: ws, bodyFat: [], lean: [], profile: nil, trendConfig: TrendConfig(), unit: .kg),
                                               now: d(60).addingTimeInterval(12 * 3600), calendar: cal)
        XCTAssertEqual(snap.latest?.state, .adaptive)
        XCTAssertEqual(snap.latest!.smoothed!, 2000 + 0.078 * 7700, accuracy: 60)
        XCTAssertEqual(snap.latest!.day, d(59))                      // the window ends yesterday
    }
}

@MainActor final class TargetWriterTests: XCTestCase {
    private var container: ModelContainer?       // the context only lives as long as its container
    private func ctx() throws -> ModelContext { let c = try SharedStore.makeContainer(inMemory: true); container = c; return c.mainContext }
    private let m = MacroTargets(protein: 150, carbs: 200, fat: 60)

    override func setUp() { StrategyStore.aggressiveStart = nil }

    func test_neverWritesBelowNineHundred() throws {
        let c = try ctx()
        let t = TargetWriter.write(kcal: 400, macros: m, source: "plan", effectiveFrom: .now, context: c)
        XCTAssertEqual(t.kcal, 900)
    }

    func test_sameDayWriteReplacesInsteadOfStacking() throws {
        let c = try ctx()
        let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!          // fixed midday: "now + 1h" crossed midnight after 11 pm
        TargetWriter.write(kcal: 2000, macros: m, source: "plan", effectiveFrom: noon, context: c)
        TargetWriter.write(kcal: 2100, macros: m, source: "checkin", effectiveFrom: noon.addingTimeInterval(3600), context: c)
        let all = try c.fetch(FetchDescriptor<DailyTarget>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all[0].kcal, 2100); XCTAssertEqual(all[0].source, "checkin")
    }

    func test_manualBelowTheCoachFloorStartsAggressiveMode() throws {
        let c = try ctx()
        let r = TargetWriter.writeManual(kcal: 1500, protein: 170, carbs: 100, fat: 40, coachFloor: 1800, context: c)
        XCTAssertEqual(r.level, .belowCoachFloor)
        XCTAssertNotNil(StrategyStore.aggressiveStart)
    }

    func test_manualAtOrAboveTheFloorEndsAggressiveMode() throws {
        let c = try ctx()
        TargetWriter.writeManual(kcal: 1500, protein: 170, carbs: 100, fat: 40, coachFloor: 1800, context: c, today: .now.addingTimeInterval(-86_400 * 3))
        TargetWriter.writeManual(kcal: 1800, protein: 170, carbs: 100, fat: 40, coachFloor: 1800, context: c)
        XCTAssertNil(StrategyStore.aggressiveStart)
    }

    func test_typingAnotherBelowFloorNumberDoesNotRestartTheCounter() throws {
        let c = try ctx()
        let start = Calendar.current.startOfDay(for: .now.addingTimeInterval(-86_400 * 9))
        TargetWriter.writeManual(kcal: 1500, protein: 170, carbs: 100, fat: 40, coachFloor: 1800, context: c, today: start)
        TargetWriter.writeManual(kcal: 1400, protein: 170, carbs: 100, fat: 40, coachFloor: 1800, context: c)
        XCTAssertEqual(StrategyStore.aggressiveStart, start)                  // still day 10, not day 1: never auto-extended
    }

    func test_typedBelowNineHundredIsRaised() throws {
        let c = try ctx()
        let r = TargetWriter.writeManual(kcal: 700, protein: 170, carbs: 0, fat: 30, coachFloor: 1800, context: c)
        XCTAssertEqual(r.level, .raisedToMinimum)
        XCTAssertEqual(try c.fetch(FetchDescriptor<DailyTarget>())[0].kcal, 900)
    }

    func test_planResolverPrefersTheActivePhase() {
        let cal = Calendar.current
        let phase = DietPhase(kind: .leanBulk, start: cal.startOfDay(for: .now), weeks: 4)
        let a = PlanResolver.resolve(goalKind: .lose, goalRateKgPerWeek: -0.5, goalKg: 70, phases: [phase], today: .now)
        XCTAssertEqual(a?.kind, .gain); XCTAssertNotNil(a?.phase)
        let b = PlanResolver.resolve(goalKind: .lose, goalRateKgPerWeek: -0.5, goalKg: 70, phases: [], today: .now)
        XCTAssertEqual(b?.rateKgPerWeek, -0.5)
        XCTAssertNil(PlanResolver.resolve(goalKind: nil, goalRateKgPerWeek: 0, goalKg: nil, phases: [], today: .now))
    }

    func test_checkInDayIsTheMostRecentChosenWeekday() {
        let cal = Calendar(identifier: .gregorian)
        let wed = cal.date(from: DateComponents(year: 2026, month: 11, day: 11))!
        StrategyStore.checkInWeekday = 1                                        // Sunday
        XCTAssertEqual(StrategyStore.latestCheckInDay(today: wed, calendar: cal), cal.date(from: DateComponents(year: 2026, month: 11, day: 8)))
        StrategyStore.checkInWeekday = 4                                        // Wednesday: today counts
        XCTAssertEqual(StrategyStore.latestCheckInDay(today: wed, calendar: cal), wed)
        StrategyStore.checkInWeekday = 1
    }
}

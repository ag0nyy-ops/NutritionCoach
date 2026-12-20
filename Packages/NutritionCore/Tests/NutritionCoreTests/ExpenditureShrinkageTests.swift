import XCTest
@testable import NutritionCore

private var shrinkCal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
private let d0 = shrinkCal.date(from: DateComponents(year: 2026, month: 8, day: 1))!
private func day(_ i: Int) -> Date { shrinkCal.date(byAdding: .day, value: i, to: d0)! }

/// The prior (Mifflin-St Jeor x activity) is shrunk toward the observed value as complete days accumulate:
/// w_prior = max(0, 1 - n_complete / 28), blended = w_prior x prior + (1 - w_prior) x observed.
final class ExpenditureShrinkageTests: XCTestCase {
    func test_priorWeightFormula() {
        XCTAssertEqual(ExpenditureEngine.priorWeight(completeDays: 0, windowDays: 28), 1)
        XCTAssertEqual(ExpenditureEngine.priorWeight(completeDays: 10, windowDays: 28), 1 - 10.0 / 28, accuracy: 1e-12)
        XCTAssertEqual(ExpenditureEngine.priorWeight(completeDays: 28, windowDays: 28), 0)
        XCTAssertEqual(ExpenditureEngine.priorWeight(completeDays: 40, windowDays: 28), 0)           // never negative
    }

    private let profile = SeedProfile(sex: .male, birthDate: shrinkCal.date(from: DateComponents(year: 1988, month: 3, day: 1))!, heightCm: 180.3, activity: .active)

    /// Your numbers: eating 1,661 a day, true expenditure 1,983 (observed), prior far above that.
    private func input(truth: Double = 1983, intake: Double = 1661, length: Int = 60, loggedFrom: Int = 0, loggedWhere: (Int) -> Bool = { _ in true }) -> ExpenditureInput {
        let kcalPerKg: Double = 3500 / WeightUnit.kgPerLb
        let kgPerDay: Double = (intake - truth) / kcalPerKg
        let ws = (0..<length).map { WeighIn(date: day($0), kg: 95 + kgPerDay * Double($0)) }
        let days = (0..<length).filter { $0 >= loggedFrom && loggedWhere($0) }.map { DayIntake(day: day($0), kcal: intake, entries: 5, markedComplete: true) }
        let trend = TrendWeight.compute(ws, through: day(length - 1), calendar: shrinkCal)
        return ExpenditureInput(days: days, trend: trend, profile: profile)
    }

    func test_yourNumbersConvergeToTheObservedValueByDay28() {
        let ex = input(length: 70, loggedFrom: 20)
        let cfg = ExpenditureConfig(unit: .lb)
        let series = ExpenditureEngine.series(from: day(20), through: day(69), input: ex, config: cfg, calendar: shrinkCal)
        let seed = series.first!.seed!
        XCTAssertGreaterThan(seed, 2700)                                                  // a prior well above what the data says
        // the first days (fewer than 14 complete) are the prior alone
        XCTAssertEqual(series[5].smoothed!, seed, accuracy: seed * 0.02)         // the prior itself drifts a little as the weight changes
        // 28 complete days in: the data weight is 100%
        let at28 = series.first { $0.completeDays >= 28 }!
        XCTAssertEqual(ExpenditureEngine.priorWeight(completeDays: at28.completeDays, windowDays: 28), 0, accuracy: 1e-12)
        XCTAssertEqual(at28.raw!, 1983, accuracy: 15)
        // the shown value has walked down at most 75 a day and ends within 100 of 1,983 once the window is full
        let settled = series.first { $0.completeDays >= 28 }!
        let i = series.firstIndex { $0.day == settled.day }!
        XCTAssertEqual(series[min(series.count - 1, i + 3)].smoothed!, 1983, accuracy: 100)
        for k in 1..<series.count { XCTAssertLessThanOrEqual(series[k - 1].smoothed! - series[k].smoothed!, 75.0001) }
    }

    func test_halfTheWindowCompleteBlendsHalfPriorHalfObserved() {
        let ex = input(length: 60, loggedFrom: 40)                                       // 20 complete days at day 59
        let r = ExpenditureEngine.estimate(endingOn: day(59), previous: nil, input: ex, config: ExpenditureConfig(unit: .lb), calendar: shrinkCal)
        XCTAssertEqual(r.state, ExpenditureResult.State.adaptive)
        let n = Double(r.completeDays)
        let wPrior: Double = max(0, 1 - n / 28)
        let blended: Double = wPrior * r.seed! + (1 - wPrior) * r.raw!
        XCTAssertEqual(r.target!, blended, accuracy: 1e-6)
        XCTAssertEqual(r.blendWeight, 1 - wPrior, accuracy: 1e-9)
    }

    func test_sparseLoggingKeepsThePriorHigh() {
        // 10 of the last 28 days complete (every third day or so): not enough to leave the prior
        let ex = input(loggedWhere: { ($0 % 3) == 0 })
        let r = ExpenditureEngine.estimate(endingOn: day(59), previous: nil, input: ex, config: ExpenditureConfig(unit: .lb), calendar: shrinkCal)
        XCTAssertLessThanOrEqual(r.completeDays, 10)
        XCTAssertGreaterThan(ExpenditureEngine.priorWeight(completeDays: r.completeDays, windowDays: 28), 0.6)
        XCTAssertEqual(r.state, ExpenditureResult.State.seeded)                                                  // under 14 complete days the data isn't used at all
        XCTAssertEqual(r.smoothed!, r.seed!, accuracy: 0.5)
    }

    func test_safetyConstantsAreUnchanged() {
        XCTAssertEqual(ExpenditureConfig().maxDailyMove, 75)
        XCTAssertEqual(ExpenditureConfig().smoothing, 0.3)
        XCTAssertEqual(StrategyLimits.maxCheckInStepKcal, 150)
        XCTAssertEqual(StrategyLimits.conservativeStepKcal, 75)
        XCTAssertEqual(StrategyLimits.minCompleteDaysForFullSteps, 21)
        XCTAssertEqual(StrategyLimits.coachMinKcal, 1200)
        XCTAssertEqual(StrategyLimits.absoluteMinKcal, 900)
        XCTAssertEqual(StrategyLimits.coachFloor(bmr: 2000), 1500)            // 75% of BMR since the fast-cut change
        XCTAssertEqual(StrategyLimits.coachFloor(bmr: 1000), 1200)
        XCTAssertEqual(StrategyLimits.maxCutPercentPerWeek, 1.5)
        XCTAssertEqual(StrategyLimits.maxBulkPercentPerWeek, 0.5)
    }
}

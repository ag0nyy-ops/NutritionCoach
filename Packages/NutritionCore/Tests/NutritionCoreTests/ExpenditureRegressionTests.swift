import XCTest
@testable import NutritionCore

// FOUND ON REAL DATA. The expenditure used to read the weight change off the smoothed trend, which lags a fast fall.
// The weight change now comes from a regression through the raw weigh-ins over the window (see ExpenditureEngine).
// Constant intake, known truth, noisy scale, a fast fall that then slows: the engine must land within 150 kcal/day of the truth (was +223).
final class ExpenditureRegressionTests: XCTestCase {
    func test_expenditureAfterAFastFallThatSlows() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d0 = cal.date(from: DateComponents(year: 2026, month: 8, day: 1))!
        func day(_ i: Int) -> Date { cal.date(byAdding: .day, value: i, to: d0)! }
        var seed: UInt64 = 7
        func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return (Double(seed >> 33) / Double(1 << 31) - 0.5) * 2.4 }   // about +/-1.2 lb
        let intake = 1661.0, n = 80
        func truth(_ i: Int) -> Double { i <= 52 ? 196 - 2.5 * Double(i) / 7 : (196 - 2.5 * 52 / 7) - 0.9 * Double(i - 52) / 7 }     // lb
        let ws = (0...n).map { WeighIn(date: day($0), kg: (truth($0) + noise()) * 0.45359237) }
        let days = (0...n).map { DayIntake(day: day($0), kcal: intake, entries: 4, markedComplete: true) }
        let trend = TrendWeight.compute(ws, config: TrendConfig(), through: day(n), calendar: cal)
        let r = ExpenditureEngine.estimate(endingOn: day(n), previous: nil, input: ExpenditureInput(days: days, trend: trend), config: ExpenditureConfig(unit: .lb), calendar: cal)
        let startIndex = (cal.dateComponents([.day], from: d0, to: r.windowStart).day ?? 0) - 1
        let trueExpenditure = intake - (truth(n) - truth(startIndex)) * 3500 / 28
        // measured: engine 2,333 vs truth 2,110 (+223 kcal/day); the same overshoot showed up on a real log
        XCTAssertEqual(r.raw ?? 0, trueExpenditure, accuracy: 150, "engine raw \(r.raw ?? 0) vs true \(trueExpenditure)")
    }
}

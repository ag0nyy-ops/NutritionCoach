import XCTest
@testable import NutritionCore

/// A simulated person: true expenditure `tdee`, eating `intake(i)`, weight following the energy balance (7,700 kcal/kg).
struct Sim {
    var tdee = 2600.0
    var startKg = 90.0
    var length = 70
    var intake: (Int) -> Double = { _ in 2000 }
    var weighNoise = 0.5
    var weighs: (Int) -> Bool = { _ in true }
    var logged: (Int) -> Bool = { _ in true }          // does the day exist in the log, and is it marked complete
    var imported: (Int) -> Bool = { _ in false }
    var spike: (Int) -> Double = { _ in 0 }
    var seed: UInt64 = 7

    func run() -> (days: [DayIntake], weighIns: [WeighIn]) {
        var rng = SeededRNG(s: seed)
        var kg = startKg
        var days: [DayIntake] = [], ws: [WeighIn] = []
        for i in 0..<length {
            let eaten = intake(i)
            let n = gaussian(&rng, sd: weighNoise)            // always drawn, so variants differ only where intended
            if weighs(i) { ws.append(WeighIn(date: day(i), kg: kg + n + spike(i))) }
            if logged(i) {
                let imp = imported(i)
                days.append(DayIntake(day: day(i, hour: 0), kcal: eaten, importedKcal: imp ? eaten : 0, entries: 5, markedComplete: !imp))
            }
            kg += (eaten - tdee) / 7700
        }
        return (days, ws)
    }
}

private let profile = SeedProfile(sex: .male, birthDate: cal.date(from: DateComponents(year: 1996, month: 3, day: 1))!, heightCm: 180, activity: .moderate)

private func estimate(_ sim: Sim, end: Int, previous: Double? = nil, profile: SeedProfile? = nil,
                      composition: [BodyCompositionPoint] = [], unit: WeightUnit = .kg) -> ExpenditureResult {
    let (days, ws) = sim.run()
    let trend = TrendWeight.compute(ws, through: day(end, hour: 0), calendar: cal)
    let input = ExpenditureInput(days: days, trend: trend, composition: composition, profile: profile)
    return ExpenditureEngine.estimate(endingOn: day(end, hour: 0), previous: previous, input: input, config: ExpenditureConfig(unit: unit), calendar: cal)
}

final class ExpenditureSeedTests: XCTestCase {
    func test_mifflinStJeor() {
        // man, 80 kg, 180 cm, 30 y: 10·80 + 6.25·180 − 5·30 + 5 = 1,780
        XCTAssertEqual(ExpenditureSeed.bmr(sex: .male, weightKg: 80, heightCm: 180, age: 30), 1780, accuracy: 0.01)
        // woman, 60 kg, 165 cm, 25 y: 600 + 1031.25 − 125 − 161 = 1,345.25
        XCTAssertEqual(ExpenditureSeed.bmr(sex: .female, weightKg: 60, heightCm: 165, age: 25), 1345.25, accuracy: 0.01)
        XCTAssertEqual(ExpenditureSeed.bmr(sex: .unspecified, weightKg: 80, heightCm: 180, age: 30), 1780 - 83, accuracy: 0.01)
    }

    func test_activityMultiplierApplied() {
        let p = SeedProfile(sex: .male, birthDate: cal.date(byAdding: .year, value: -30, to: day(0))!, heightCm: 180, activity: .moderate)
        let k = ExpenditureSeed.kcal(p, weightKg: 80, on: day(0), calendar: cal)
        XCTAssertEqual(k, 1780 * 1.55, accuracy: 15)             // age is fractional, so allow a little
        XCTAssertGreaterThan(ActivityLevel.active.multiplier, ActivityLevel.light.multiplier)
    }
}

final class CompletenessTests: XCTestCase {
    private func d(_ kcal: Double, imported: Double = 0, entries: Int = 5, marked: Bool = false) -> DayIntake {
        DayIntake(day: day(0, hour: 0), kcal: kcal, importedKcal: imported, entries: entries, markedComplete: marked)
    }

    func test_markedDayCountsWhenPlausible() {
        XCTAssertEqual(Completeness.verdict(d(2100, marked: true), usualKcal: 2100), .complete(imported: false))
        XCTAssertEqual(Completeness.verdict(d(500, marked: true), usualKcal: 2100), .complete(imported: false))
        XCTAssertEqual(Completeness.verdict(d(8000, marked: true), usualKcal: 2100), .complete(imported: false))
    }

    func test_zeroOrTinyDayMarkedCompleteByMistakeIsIgnored() {
        XCTAssertEqual(Completeness.verdict(d(0, entries: 0, marked: true), usualKcal: 2100), .incomplete(.tooLow))
        XCTAssertEqual(Completeness.verdict(d(120, entries: 1, marked: true), usualKcal: 2100), .incomplete(.tooLow))
        XCTAssertEqual(Completeness.verdict(d(499, marked: true), usualKcal: 2100), .incomplete(.tooLow))
        XCTAssertEqual(Completeness.verdict(d(9500, marked: true), usualKcal: 2100), .incomplete(.tooHigh))
    }

    func test_unmarkedLoggedDayIsNeverComplete() {
        XCTAssertEqual(Completeness.verdict(d(2300), usualKcal: 2100), .incomplete(.notMarked))
        XCTAssertEqual(Completeness.verdict(nil, usualKcal: 2100), .incomplete(.noData))
        XCTAssertEqual(Completeness.verdict(d(0, entries: 0), usualKcal: 2100), .incomplete(.noData))
    }

    func test_importedDayRule() {
        XCTAssertEqual(Completeness.verdict(d(2200, imported: 2200, entries: 6), usualKcal: 2200), .complete(imported: true))
        // a single snack, or a day with almost nothing, is not a day
        XCTAssertEqual(Completeness.verdict(d(250, imported: 250, entries: 1), usualKcal: 2200), .incomplete(.tooLow))
        XCTAssertEqual(Completeness.verdict(d(950, imported: 950, entries: 5), usualKcal: 2200), .incomplete(.tooLow))
        // enough calories but only a couple of foods
        XCTAssertEqual(Completeness.verdict(d(1500, imported: 1500, entries: 2), usualKcal: 2200), .incomplete(.tooFewEntries))
        // over 1,000 but under half your usual day
        XCTAssertEqual(Completeness.verdict(d(1050, imported: 1050, entries: 4), usualKcal: 2400), .incomplete(.belowUsual))
        XCTAssertEqual(Completeness.verdict(d(8800, imported: 8800, entries: 9), usualKcal: 2400), .incomplete(.tooHigh))
        // exactly at the boundaries
        XCTAssertEqual(Completeness.verdict(d(1000, imported: 1000, entries: 3), usualKcal: 1900), .complete(imported: true))
        XCTAssertEqual(Completeness.verdict(d(1200, imported: 1200, entries: 3), usualKcal: 2400), .complete(imported: true))
    }

    func test_mostlyLoggedHereDayIsNotAutoCompleted() {
        // 50% imported, 50% logged here, not marked: the app can't know it's whole
        XCTAssertEqual(Completeness.verdict(d(2000, imported: 1000), usualKcal: 2000), .incomplete(.notMarked))
    }

    func test_median() {
        XCTAssertEqual(Completeness.median([]), 0)
        XCTAssertEqual(Completeness.median([3, 1, 2]), 2)
        XCTAssertEqual(Completeness.median([4, 1, 2, 3]), 2.5)
    }
}

final class ExpenditureMathTests: XCTestCase {
    /// Hand-built trend so the arithmetic is checked exactly, with no filter in the way.
    private func input(intake: Double, startKg: Double, endKg: Double, endIndex e: Int = 40, spanDays: Int = 28) -> ExpenditureInput {
        let t0 = e - spanDays
        let pts = (t0...e).map { i -> TrendPoint in
            let f = Double(i - t0) / Double(spanDays)
            return TrendPoint(day: day(i, hour: 0), scaleKg: startKg + (endKg - startKg) * f, trendKg: startKg + (endKg - startKg) * f, sigma: 0.5, trendSigma: 0.1)
        }
        let days = ((e - 27)...e).map { DayIntake(day: day($0, hour: 0), kcal: intake, entries: 5, markedComplete: true) }
        return ExpenditureInput(days: days, trend: pts)
    }

    func test_poundsUseThirtyFiveHundred() {
        // lost 2 lb over 28 days eating 2,000: 2,000 + 2 × 3,500 / 28 = 2,250
        let lb = WeightUnit.kgPerLb
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: input(intake: 2000, startKg: 80, endKg: 80 - 2 * lb),
                                           config: ExpenditureConfig(unit: .lb), calendar: cal)
        XCTAssertEqual(r.raw!, 2250, accuracy: 0.5)
        XCTAssertEqual(r.spanDays, 28)
        XCTAssertEqual(r.completeDays, 28)
        XCTAssertEqual(r.densitySource, .flat)
    }

    func test_kilogramsUseSevenSeven() {
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: input(intake: 2000, startKg: 80, endKg: 79),
                                           config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.raw!, 2000 + 7700.0 / 28, accuracy: 0.5)
        XCTAssertEqual(r.density, 7700)
    }

    func test_gainingWeightMeansExpenditureBelowIntake() {
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: input(intake: 3200, startKg: 70, endKg: 71),
                                           config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.raw!, 3200 - 7700.0 / 28, accuracy: 0.5)
    }

    func test_maintenanceEqualsIntake() {
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: input(intake: 2400, startKg: 75, endKg: 75),
                                           config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.raw!, 2400, accuracy: 0.01)
    }

    func test_usesRegressionThroughRawWeighInsNotTheTrendEndpoints() {
        // CALCULATION CHANGE: the weight change is the slope of a regression through the raw weigh-ins in the window.
        // The trend here is made to claim a 2 kg fall while the scale is flat: the answer is plain intake, and the trend is only displayed.
        var i = input(intake: 2400, startKg: 77, endKg: 75)
        i.trend = i.trend.map { var q = $0; q.scaleKg = 75; return q }
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: i, config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.raw!, 2400, accuracy: 0.01)
        XCTAssertEqual(r.trendChangeKg!, -2, accuracy: 0.001)          // still reported for display
        XCTAssertEqual(r.changeKg!, 0, accuracy: 1e-9)
        XCTAssertNotNil(r.confidence.disagreement)                     // the scale and the trend disagree, so confidence says so
    }

    func test_oneWildReadingDoesNotTiltTheRegression() {
        // flat weight, one water-weight spike of +4 kg in the middle: the spike is dropped, not averaged in
        var i = input(intake: 2400, startKg: 75, endKg: 75)
        i.trend = i.trend.enumerated().map { n, p in var q = p; q.scaleKg = 75 + (n == 14 ? 4 : (n % 2 == 0 ? 0.1 : -0.1)); return q }
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: i, config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.regressionDropped, 1)
        XCTAssertEqual(r.raw!, 2400, accuracy: 25)
    }

    func test_agreeingTrendAndRegressionKeepConfidence() {
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: input(intake: 2400, startKg: 76, endKg: 75),
                                           config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertNil(r.confidence.disagreement)
        XCTAssertEqual(r.regressionKgPerWeek!, r.trendKgPerWeek!, accuracy: 1e-6)
    }

    func test_incompleteDaysAreLeftOutOfTheAverage() {
        var i = input(intake: 2400, startKg: 75, endKg: 75)
        // 8 days that are only partly logged: not marked complete, tiny totals
        i.days = i.days.enumerated().map { n, d in n < 8 ? DayIntake(day: d.day, kcal: 400, entries: 1, markedComplete: false) : d }
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: i, config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.completeDays, 20)
        XCTAssertEqual(r.avgIntake!, 2400, accuracy: 0.01)
    }

    func test_windowEndsYesterdayAndIsTwentyEightDays() {
        let r = ExpenditureEngine.estimate(endingOn: day(40, hour: 0), previous: nil, input: input(intake: 2000, startKg: 80, endKg: 80), calendar: cal)
        XCTAssertEqual(r.rows.count, 28)
        XCTAssertEqual(r.rows.first!.day, day(13, hour: 0))
        XCTAssertEqual(r.rows.last!.day, day(40, hour: 0))
    }
}

final class ExpenditureScenarioTests: XCTestCase {
    func test_maintenance() {
        let r = estimate(Sim(tdee: 2600, intake: { _ in 2600 }), end: 60)
        XCTAssertEqual(r.state, .adaptive)
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 100)
    }

    func test_cut() {
        // eating 600 under, losing ~0.55 lb/week
        let r = estimate(Sim(tdee: 2600, intake: { _ in 2000 }), end: 60)
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 120)
        XCTAssertLessThan(r.avgIntake!, r.smoothed!)
    }

    func test_bulk() {
        let r = estimate(Sim(tdee: 2600, intake: { _ in 3100 }), end: 60)
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 120)
        XCTAssertGreaterThan(r.avgIntake!, r.smoothed!)
    }

    func test_aggressiveCutAndInPounds() {
        let r = estimate(Sim(tdee: 3000, startKg: 100, intake: { _ in 2000 }), end: 60, unit: .lb)
        XCTAssertEqual(r.smoothed!, 3000, accuracy: 150)          // 3,500 per lb is 0.2% off 7,700 per kg
    }

    func test_missingWeighIns() {
        let every3 = estimate(Sim(weighs: { $0 % 3 == 0 }), end: 60)
        let daily = estimate(Sim(), end: 60)
        XCTAssertEqual(every3.state, .adaptive)
        // CALCULATION CHANGE: a regression through 10 readings is noisier than through 28 (about 140 kcal/day at 0.5 kg of scale noise),
        // so the sparse case is judged against the truth (2,600) with room for that, not against the daily case within 150
        XCTAssertEqual(daily.smoothed!, 2600, accuracy: 150)
        XCTAssertEqual(every3.smoothed!, 2600, accuracy: 250)
        XCTAssertEqual(every3.weighIns, 10)
    }

    func test_tooFewWeighInsFallsBackToTheSeed() {
        let r = estimate(Sim(weighs: { [34, 45, 59].contains($0) }), end: 60, profile: profile)
        XCTAssertEqual(r.state, .seeded)
        XCTAssertNil(r.raw)
        XCTAssertEqual(r.smoothed!, r.seed!, accuracy: 0.001)
        XCTAssertTrue(r.shortfalls.contains { $0.contains("weigh-ins") })
    }

    func test_refeedDay() {
        // one 5,000 kcal day inside the window; the sim's weight really does respond to it
        let r = estimate(Sim(tdee: 2600, intake: { $0 == 50 ? 5000 : 2000 }), end: 60)
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 120)
        XCTAssertEqual(r.completeDays, 28)                          // a big day is still a complete day
    }

    func test_travelGapInTheFoodLog() {
        // ten days with no logging at all (weight keeps being measured): 18 complete days still clears 14
        let r = estimate(Sim(logged: { !(35...44).contains($0) }), end: 60)
        XCTAssertEqual(r.completeDays, 18)
        XCTAssertEqual(r.state, .adaptive)
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 130)
    }

    func test_travelGapLongerThanTheWindowAllows() {
        // only 12 logged days in the window: back to the seed
        let r = estimate(Sim(logged: { !(35...50).contains($0) }), end: 60, profile: profile)
        XCTAssertEqual(r.completeDays, 12)
        XCTAssertEqual(r.state, .seeded)
    }

    func test_staleScaleDoesNotReadAsNoChange() {
        // no weigh-ins for the last 8 days: the trend is carried flat there, which must not be used as "weight didn't move"
        let r = estimate(Sim(weighs: { $0 < 53 || $0 > 60 }), end: 60)
        XCTAssertEqual(r.state, .adaptive)
        XCTAssertLessThan(r.trendEndDay!, day(60, hour: 0))
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 150)
    }

    func test_waterWeightSpikeBarelyMovesIt() {
        let clean = estimate(Sim(), end: 60)
        let salty = estimate(Sim(spike: { $0 == 59 ? 2.5 : ($0 == 60 ? 1.8 : 0) }), end: 60)
        XCTAssertEqual(salty.smoothed!, clean.smoothed!, accuracy: 150)
    }

    func test_midWindowSpikeBarelyMovesIt() {
        let clean = estimate(Sim(), end: 60)
        let salty = estimate(Sim(spike: { $0 == 45 ? 3 : 0 }), end: 60)
        XCTAssertEqual(salty.smoothed!, clean.smoothed!, accuracy: 60)
    }

    func test_zeroDayLoggedByMistakeIsIgnored() {
        let clean = estimate(Sim(), end: 60)
        let (days, ws) = Sim().run()
        var withZero = days
        let i = withZero.firstIndex { $0.day == day(50, hour: 0) }!
        withZero[i] = DayIntake(day: day(50, hour: 0), kcal: 0, entries: 0, markedComplete: true)
        let trend = TrendWeight.compute(ws, through: day(60, hour: 0), calendar: cal)
        let r = ExpenditureEngine.estimate(endingOn: day(60, hour: 0), previous: nil, input: ExpenditureInput(days: withZero, trend: trend),
                                           config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.completeDays, 27)
        XCTAssertEqual(r.rows.first { $0.day == day(50, hour: 0) }!.verdict, .incomplete(.tooLow))
        XCTAssertEqual(r.avgIntake!, clean.avgIntake!, accuracy: 0.001)         // the zero did not pull the average down
    }

    func test_veryNoisyWeightsLowerConfidenceAndWidenUncertainty() {
        let clean = estimate(Sim(weighNoise: 0.3), end: 60)
        let noisy = estimate(Sim(weighNoise: 1.8), end: 60)
        XCTAssertGreaterThan(noisy.confidence.uncertaintyKcal!, clean.confidence.uncertaintyKcal!)
        XCTAssertLessThanOrEqual(noisy.confidence.level, clean.confidence.level)
        XCTAssertLessThan(noisy.confidence.score, clean.confidence.score)
        XCTAssertEqual(noisy.confidence.factors.first { $0.kind == .scaleNoise }!.value, noisy.confidence.uncertaintyKcal!)
    }

    func test_exactlyFourteenDaysUsesData_thirteenDoesNot() {
        // the 14 most recent days are complete, the 14 before them are not logged
        let at14 = estimate(Sim(logged: { $0 >= 47 }), end: 60, profile: profile)
        XCTAssertEqual(at14.completeDays, 14)
        XCTAssertEqual(at14.state, .adaptive)
        XCTAssertNotNil(at14.raw)
        let at13 = estimate(Sim(logged: { $0 >= 48 }), end: 60, profile: profile)
        XCTAssertEqual(at13.completeDays, 13)
        XCTAssertEqual(at13.state, .seeded)
        XCTAssertEqual(at13.smoothed!, at13.seed!, accuracy: 0.001)
    }

    func test_seedBlendIsOneMinusCompleteDaysOver28() {          // CALCULATION CHANGE: was a ramp from 7 to 28 days
        func w(_ completeDays: Int) -> ExpenditureResult { estimate(Sim(logged: { $0 > 60 - completeDays }), end: 60, profile: profile) }
        let r14 = w(14), r21 = w(21), r28 = w(28)
        XCTAssertEqual(r14.blendWeight, 14.0 / 28, accuracy: 1e-9)
        XCTAssertEqual(r21.blendWeight, 21.0 / 28, accuracy: 1e-9)
        XCTAssertEqual(r28.blendWeight, 1, accuracy: 1e-9)
        XCTAssertEqual(r14.target!, (1 - r14.blendWeight) * r14.seed! + r14.blendWeight * r14.raw!, accuracy: 1e-6)
        XCTAssertEqual(r28.target!, r28.raw!, accuracy: 1e-6)
    }

    func test_noProfileAndNoDataNeedsAProfile() {
        let r = estimate(Sim(length: 5), end: 4)
        XCTAssertEqual(r.state, .needsProfile)
        XCTAssertNil(r.smoothed)
        XCTAssertEqual(r.confidence.level, .low)
    }

    func test_dataStandsAloneWithoutAProfile() {
        let r = estimate(Sim(), end: 60)
        XCTAssertEqual(r.blendWeight, 1)
        XCTAssertEqual(r.smoothed!, r.raw!, accuracy: 1e-9)
    }

    func test_importedHistoryWorksFromDayOne() {
        // every day came from Health: nothing marked complete, yet the days qualify and the estimate works
        let r = estimate(Sim(imported: { _ in true }), end: 60)
        XCTAssertEqual(r.state, .adaptive)
        XCTAssertEqual(r.completeDays, 28)
        XCTAssertEqual(r.importedCompleteDays, 28)
        XCTAssertEqual(r.smoothed!, 2600, accuracy: 120)
    }

    func test_importedSnackDaysAreNotCounted() {
        // every other imported day is a lone 300 kcal snack
        let (days, ws) = Sim(imported: { _ in true }).run()
        let thin = days.enumerated().map { n, d in n % 2 == 0 ? DayIntake(day: d.day, kcal: 300, importedKcal: 300, entries: 1) : d }
        let trend = TrendWeight.compute(ws, through: day(60, hour: 0), calendar: cal)
        let r = ExpenditureEngine.estimate(endingOn: day(60, hour: 0), previous: nil, input: ExpenditureInput(days: thin, trend: trend, profile: profile),
                                           config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(r.completeDays, 14)
        XCTAssertEqual(r.avgIntake!, 2000, accuracy: 0.001)
    }
}

final class ExpenditureSmoothingTests: XCTestCase {
    private func seededOnly(previous: Double?) -> ExpenditureResult {
        // no weigh-ins at all: the target is the seed
        let (days, _) = Sim(length: 20).run()
        return ExpenditureEngine.estimate(endingOn: day(19, hour: 0), previous: previous,
                                          input: ExpenditureInput(days: days, trend: [TrendPoint(day: day(0, hour: 0), scaleKg: 90, trendKg: 90)], profile: profile),
                                          config: ExpenditureConfig(unit: .kg), calendar: cal)
    }

    func test_ewmaBlendsWithYesterday() {
        let seed = seededOnly(previous: nil).seed!
        let r = seededOnly(previous: seed - 100)
        XCTAssertEqual(r.smoothed!, (seed - 100) + 0.3 * 100, accuracy: 1e-6)
        XCTAssertFalse(r.wasClamped)
    }

    func test_dailyMoveIsClamped() {
        let seed = seededOnly(previous: nil).seed!
        let up = seededOnly(previous: seed - 1000)
        XCTAssertEqual(up.smoothed!, seed - 1000 + 75, accuracy: 1e-6)
        XCTAssertTrue(up.wasClamped)
        let down = seededOnly(previous: seed + 1000)
        XCTAssertEqual(down.smoothed!, seed + 1000 - 75, accuracy: 1e-6)
    }

    func test_replayNeverMovesMoreThanSeventyFivePerDay() {
        // intake steps up 800 kcal halfway: a raw estimate would jump, the smoothed number must not
        let sim = Sim(length: 120, intake: { $0 < 70 ? 2000 : 2800 })
        let (days, ws) = sim.run()
        let trend = TrendWeight.compute(ws, through: day(119, hour: 0), calendar: cal)
        let series = ExpenditureEngine.series(from: day(20, hour: 0), through: day(119, hour: 0),
                                              input: ExpenditureInput(days: days, trend: trend, profile: profile), config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertGreaterThan(series.count, 90)
        for (a, b) in zip(series, series.dropFirst()) { XCTAssertLessThanOrEqual(abs(b.smoothed! - a.smoothed!), 75.0001) }
    }

    func test_replayConvergesOnTheTruth() {
        let sim = Sim(tdee: 2700, length: 140, intake: { _ in 2200 })
        let (days, ws) = sim.run()
        let trend = TrendWeight.compute(ws, through: day(139, hour: 0), calendar: cal)
        let series = ExpenditureEngine.series(from: day(0, hour: 0), through: day(139, hour: 0),
                                              input: ExpenditureInput(days: days, trend: trend, profile: profile), config: ExpenditureConfig(unit: .kg), calendar: cal)
        XCTAssertEqual(series.first!.state, .seeded)
        XCTAssertEqual(series.last!.smoothed!, 2700, accuracy: 100)
    }

    func test_weeklyBlocks() {
        let sim = Sim(length: 100)
        let (days, ws) = sim.run()
        let trend = TrendWeight.compute(ws, through: day(99, hour: 0), calendar: cal)
        let series = ExpenditureEngine.series(from: day(30, hour: 0), through: day(99, hour: 0),
                                              input: ExpenditureInput(days: days, trend: trend), config: ExpenditureConfig(unit: .kg), calendar: cal)
        let blocks = ExpenditureWeeks.blocks(series, count: 8, calendar: cal)
        XCTAssertEqual(blocks.count, 8)
        XCTAssertEqual(blocks.last!.endDay, day(99, hour: 0))
        XCTAssertEqual(blocks.last!.intake!, 2000, accuracy: 0.001)
        XCTAssertEqual(blocks.last!.expenditure, series.last!.smoothed!, accuracy: 1e-9)
    }
}

final class ExpenditureCompositionTests: XCTestCase {
    private func points(fatShare: Double, count: Int = 8, span: Int = 28, endIndex e: Int = 60, kgChange: Double = -2) -> [BodyCompositionPoint] {
        (0..<count).map { n in
            let f = Double(n) / Double(count - 1)
            return BodyCompositionPoint(day: day(e - span + Int(f * Double(span)), hour: 0), fatKg: 20 + kgChange * fatShare * f, leanKg: 70 + kgChange * (1 - fatShare) * f)
        }
    }
    private func run(_ comp: [BodyCompositionPoint], unit: WeightUnit = .kg) -> ExpenditureResult {
        let (days, ws) = Sim(tdee: 2600).run()
        let trend = TrendWeight.compute(ws, through: day(60, hour: 0), calendar: cal)
        return ExpenditureEngine.estimate(endingOn: day(60, hour: 0), previous: nil,
                                          input: ExpenditureInput(days: days, trend: trend, composition: comp), config: ExpenditureConfig(unit: unit), calendar: cal)
    }

    func test_fatHeavyLossUsesALowerDensity() {
        let flat = run([])
        let comp = run(points(fatShare: 0.8))
        guard case .composition(let share) = comp.densitySource else { return XCTFail("should have used composition") }
        XCTAssertEqual(share, 0.8, accuracy: 0.01)
        XCTAssertEqual(comp.density, 0.8 * 7700 + 0.2 * 1800, accuracy: 25)
        XCTAssertLessThan(comp.density, flat.density)
        // a lighter density means the same weight loss accounts for fewer kcal, so the estimate is lower than the flat one
        XCTAssertLessThan(comp.raw!, flat.raw!)
    }

    func test_allFatEqualsFlat() {
        let comp = run(points(fatShare: 1.0))
        XCTAssertEqual(comp.density, 7700, accuracy: 1)
    }

    func test_poundsUserGetsThirtyFiveHundredPerLbForTheFatShare() {
        let comp = run(points(fatShare: 1.0), unit: .lb)
        XCTAssertEqual(comp.density, 3500 / WeightUnit.kgPerLb, accuracy: 1)
    }

    func test_thinDataFallsBackToFlat() {
        XCTAssertEqual(run(points(fatShare: 0.8, count: 4)).densitySource, .flat)              // too few readings (needs 5)
        XCTAssertEqual(run(points(fatShare: 0.8, count: 6, span: 9)).densitySource, .flat)     // too short a span
        XCTAssertEqual(run([]).densitySource, .flat)
    }

    func test_tinyChangeFallsBackToFlat() {
        XCTAssertEqual(run(points(fatShare: 0.8, kgChange: -0.2)).densitySource, .flat)
    }

    func test_splitThatDisagreesWithTheTrendWeightFallsBackToFlat() {
        // the scale says ~2.2 kg lost; the body-fat readings claim 6 kg: one of them is noise, so use the flat density
        XCTAssertEqual(run(points(fatShare: 0.8, kgChange: -6)).densitySource, .flat)
        XCTAssertEqual(run(points(fatShare: 0.8, kgChange: +2)).densitySource, .flat)
    }

    func test_noisyReadingsFallBackToFlat() {
        // same average change as a clean fat-heavy loss, but the readings bounce ±2 kg around the line
        var rng = SeededRNG(s: 99)
        let noisy = points(fatShare: 0.8, count: 6).map { p in
            BodyCompositionPoint(day: p.day, fatKg: p.fatKg + gaussian(&rng, sd: 2), leanKg: p.leanKg + gaussian(&rng, sd: 2))
        }
        XCTAssertEqual(run(noisy).densitySource, .flat)
    }

    func test_recompositionFallsBackToFlat() {
        // fat down 2 kg, lean up 1.5 kg: "what share of the change was fat" has no sensible answer
        let pts = (0..<8).map { n -> BodyCompositionPoint in
            let f = Double(n) / 7
            return BodyCompositionPoint(day: day(32 + Int(f * 28), hour: 0), fatKg: 20 - 2 * f, leanKg: 70 + 1.5 * f)
        }
        XCTAssertEqual(run(pts).densitySource, .flat)
    }

    func test_shareIsKeptInSaneRange() {
        // lean-only loss would be share 0; it is floored so one bad scale can't zero out the fat
        let comp = run(points(fatShare: 0.0))
        guard case .composition(let share) = comp.densitySource else { return XCTFail() }
        XCTAssertEqual(share, 0.2, accuracy: 1e-9)
    }
}

final class ExpenditureConfidenceTests: XCTestCase {
    func test_cleanFullWindowIsHigh() {
        let r = estimate(Sim(weighNoise: 0.3), end: 60)
        XCTAssertEqual(r.confidence.level, .high)
        XCTAssertEqual(r.confidence.factors.first { $0.kind == .completeDays }!.value, 28)
        XCTAssertEqual(r.confidence.factors.first { $0.kind == .weighIns }!.value, 28)
    }

    func test_seededIsAlwaysLow() {
        let r = estimate(Sim(length: 10), end: 9, profile: profile)
        XCTAssertEqual(r.state, .seeded)
        XCTAssertEqual(r.confidence.level, .low)
    }

    func test_fewerCompleteDaysCapsAtMedium() {
        let r = estimate(Sim(weighNoise: 0.3, logged: { $0 >= 45 }), end: 60)      // 16 complete days
        XCTAssertEqual(r.state, .adaptive)
        XCTAssertLessThanOrEqual(r.confidence.level, .medium)
    }

    func test_mostlyImportedCapsAtMedium() {
        let r = estimate(Sim(weighNoise: 0.3, imported: { _ in true }), end: 60)
        XCTAssertEqual(r.confidence.factors.first { $0.kind == .imported }!.value, 1, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(r.confidence.level, .medium)
    }

    func test_fewWeighInsLowerTheScore() {
        let many = estimate(Sim(weighNoise: 0.3), end: 60)
        let few = estimate(Sim(weighNoise: 0.3, weighs: { $0 % 5 == 0 }), end: 60)
        XCTAssertLessThan(few.confidence.score, many.confidence.score)
        XCTAssertLessThanOrEqual(few.confidence.level, .medium)
    }
}

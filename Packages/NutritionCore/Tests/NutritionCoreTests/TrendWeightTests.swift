import XCTest
import Foundation
@testable import NutritionCore

final class TrendWeightTests: XCTestCase {
    private let plain = TrendConfig(dampenOutliers: false, startCount: 1)

    func test_constantWeightGivesFlatTrend() {
        let w = (0..<30).map { WeighIn(date: day($0), kg: 80) }
        let t = TrendWeight.compute(w, calendar: cal)
        XCTAssertEqual(t.count, 30)
        XCTAssertTrue(t.allSatisfy { abs($0.trendKg - 80) < 1e-9 })
        XCTAssertEqual(TrendWeight.weeklyRateKg(t) ?? 1, 0, accuracy: 1e-9)
    }

    func test_timeAwareAlphaAfterGap() {
        // alpha_eff = 1 - (1 - alpha)^gap, checked exactly.
        let w = [WeighIn(date: day(0), kg: 80), WeighIn(date: day(5), kg: 82)]
        let t = TrendWeight.compute(w, config: TrendConfig(alpha: 0.1, dampenOutliers: false, startCount: 1), calendar: cal)
        let expected = 80 + (1 - Foundation.pow(0.9 as Double, 5 as Double)) * 2
        XCTAssertEqual(t[5].trendKg, expected, accuracy: 1e-12)
        // and a one-day step uses plain alpha
        let t1 = TrendWeight.compute([w[0], WeighIn(date: day(1), kg: 82)], config: plain, calendar: cal)
        XCTAssertEqual(t1[1].trendKg, 80.2, accuracy: 1e-12)
    }

    func test_gapDaysInterpolateTrendAndCarryForward() {
        let w = [WeighIn(date: day(0), kg: 80), WeighIn(date: day(10), kg: 78)]
        let t = TrendWeight.compute(w, config: TrendConfig(alpha: 1, dampenOutliers: false, startCount: 1), through: day(14), calendar: cal)
        XCTAssertEqual(t[5].trendKg, 79, accuracy: 1e-9)
        XCTAssertNil(t[5].scaleKg)
        XCTAssertEqual(t[10].trendKg, 78, accuracy: 1e-9)
        XCTAssertEqual(t.count, 15)
        XCTAssertEqual(t[14].trendKg, 78, accuracy: 1e-9)   // carried forward
    }

    func test_dailyPickEarliestAverageLatest() {
        let w = [WeighIn(date: day(0, hour: 7), kg: 80), WeighIn(date: day(0, hour: 12), kg: 82), WeighIn(date: day(0, hour: 21), kg: 84)]
        func scale(_ p: DailyPick) -> Double? { TrendWeight.compute(w, config: TrendConfig(dailyPick: p, startCount: 1), calendar: cal)[0].scaleKg }
        XCTAssertEqual(scale(.earliest), 80)
        XCTAssertEqual(scale(.average), 82)
        XCTAssertEqual(scale(.latest), 84)
        // input order must not matter
        let shuffled = [w[2], w[0], w[1]]
        XCTAssertEqual(TrendWeight.compute(shuffled, config: TrendConfig(dailyPick: .earliest), calendar: cal)[0].scaleKg, 80)
    }

    func test_doubledUpDayDoesNotDoubleCount() {
        // Two weigh-ins on day 1 must move the trend exactly as one would.
        let one = [WeighIn(date: day(0), kg: 80), WeighIn(date: day(1), kg: 82)]
        let two = one + [WeighIn(date: day(1, hour: 20), kg: 90)]
        let a = TrendWeight.compute(one, config: plain, calendar: cal)
        let b = TrendWeight.compute(two, config: plain, calendar: cal)   // earliest wins
        XCTAssertEqual(a[1].trendKg, b[1].trendKg, accuracy: 1e-12)
    }

    func test_startsFromMedianOfFirstWeighIns() {
        // First weigh-in is a +5 kg outlier; trend must start near the median, not at 95.
        let vals = [95.0, 90.2, 89.8, 90.1, 89.9, 90.0, 90.1]
        let w = vals.enumerated().map { WeighIn(date: day($0.offset), kg: $0.element) }
        let t = TrendWeight.compute(w, calendar: cal)
        XCTAssertEqual(t[0].trendKg, 90.1, accuracy: 0.2)            // ~median of first 5, not 95
        XCTAssertEqual(t[0].scaleKg, 95)                             // raw dot still reported
        let naive = TrendWeight.compute(w, config: TrendConfig(startCount: 1), calendar: cal)
        XCTAssertEqual(naive[0].trendKg, 95)
        XCTAssertLessThan(abs(t[6].trendKg - 90), abs(naive[6].trendKg - 90))
    }

    func test_knownSlopeIsRecoveredThroughNoise() {
        let t = TrendWeight.compute(noisySeries(), calendar: cal)
        XCTAssertEqual(t.count, 100)
        // 60-day trend slope vs the true -0.5 lb/wk
        let lb = WeightUnit.lb.fromKg(TrendWeight.weeklyRateKg(t, window: 60)!)
        XCTAssertEqual(lb, -0.5, accuracy: 0.2)                      // one seed: within ~2 sd of the filter's noise
        // level+slope smoothing has no steady-state lag: the trend sits on the true line within the filter's noise
        XCTAssertEqual(t[99].trendKg, truth(99), accuracy: 0.45)
        // and it is much smoother than the raw scale
        let rawSwing = noisySeries().map(\.kg).enumerated().dropFirst().map { abs($0.element - noisySeries()[$0.offset - 1].kg) }.reduce(0, +)
        let trendSwing = zip(t, t.dropFirst()).map { abs($1.trendKg - $0.trendKg) }.reduce(0, +)
        XCTAssertLessThan(trendSwing, rawSwing / 3)
    }

    func test_slopeIsUnbiasedAcrossSeeds() {
        // The single-seed check above can land on a 1.5-sd draw; averaged over seeds the estimate must be on target.
        let rates = (1...30).map { seed in
            WeightUnit.lb.fromKg(TrendWeight.weeklyRateKg(TrendWeight.compute(noisySeries(seed: UInt64(seed)), calendar: cal), window: 60)!)
        }
        XCTAssertEqual(rates.reduce(0, +) / Double(rates.count), -0.5, accuracy: 0.06)
    }

    func test_spikeIsDampenedButRawDotKept() {
        let clean = TrendWeight.compute(noisySeries(), calendar: cal)
        let spiked = noisySeries(spikeDay: 60)
        let damped = TrendWeight.compute(spiked, calendar: cal)
        let undamped = TrendWeight.compute(spiked, config: TrendConfig(dampenOutliers: false), calendar: cal)
        let dDamped = damped[61].trendKg - clean[61].trendKg
        let dUndamped = undamped[61].trendKg - clean[61].trendKg
        XCTAssertGreaterThan(dUndamped, 0.2)                          // 0.1 * 2.5 kg
        XCTAssertLessThan(dDamped, 0.12)
        XCTAssertLessThan(dDamped, dUndamped * 0.6)
        XCTAssertEqual(damped[60].scaleKg!, spiked[60].kg, accuracy: 1e-12) // raw dot untouched
        // it washes out: ten days later the dampened trend is back on the clean line
        XCTAssertEqual(damped[75].trendKg, clean[75].trendKg, accuracy: 0.1)
    }

    func test_realSustainedShiftIsStillTracked() {
        // Dampening must not hide a real change: 40 days at 80, then 40 days at 82.
        var w = (0..<40).map { WeighIn(date: day($0), kg: 80 + ($0 % 2 == 0 ? 0.2 : -0.2)) }
        w += (40..<80).map { WeighIn(date: day($0), kg: 82 + ($0 % 2 == 0 ? 0.2 : -0.2)) }
        let t = TrendWeight.compute(w, calendar: cal)
        XCTAssertEqual(t[79].trendKg, 82, accuracy: 0.45)   // a 2 kg step overshoots a little before settling
    }

    func test_fiveDayGapDoesNotSpikeTrend() {
        let w = noisySeries(gap: 70..<75)
        XCTAssertEqual(w.count, 95)
        let t = TrendWeight.compute(w, calendar: cal)
        XCTAssertEqual(t.count, 100)
        XCTAssertTrue(t[70...74].allSatisfy { $0.scaleKg == nil })
        // no day-to-day jump anywhere, including right after the gap
        let maxStep = zip(t, t.dropFirst()).map { abs($1.trendKg - $0.trendKg) }.max()!
        XCTAssertLessThan(maxStep, 0.35)
        XCTAssertEqual(t[75].trendKg, truth(75), accuracy: 0.6)
    }

    func test_bandReflectsNoise() {
        let noisy = TrendWeight.compute(noisySeries(), calendar: cal).last!
        let calm = TrendWeight.compute((0..<60).map { WeighIn(date: day($0), kg: 80 + ($0 % 2 == 0 ? 0.1 : -0.1)) }, calendar: cal).last!
        XCTAssertGreaterThan(noisy.band, calm.band * 1.8)
        XCTAssertEqual(noisy.sigma, 0.6, accuracy: 0.25)                // true noise sd
    }

    func test_weeklyRateAndPercentOnCleanRamp() {
        let w = (0..<90).map { WeighIn(date: day($0), kg: 85 + trueKgPerDay * Double($0)) }
        let t = TrendWeight.compute(w, calendar: cal)
        XCTAssertEqual(WeightUnit.lb.fromKg(TrendWeight.weeklyRateKg(t)!), -0.5, accuracy: 0.01)
        let pct = TrendWeight.weeklyRatePercent(t)!
        XCTAssertEqual(pct, -0.5 * WeightUnit.kgPerLb / t.last!.trendKg * 100, accuracy: 0.01)
    }

    func test_changeOverWindows() {
        let w = (0..<40).map { WeighIn(date: day($0), kg: 80 - Double($0) * 0.1) }
        let t = TrendWeight.compute(w, config: TrendConfig(alpha: 1, dampenOutliers: false, startCount: 1), calendar: cal)
        let c7 = TrendWeight.change(t, days: 7)!
        XCTAssertEqual(c7.kg, -0.7, accuracy: 1e-9)
        XCTAssertEqual(c7.percent, -0.7 / (80 - 0.1 * 32) * 100, accuracy: 1e-9)
        XCTAssertEqual(TrendWeight.change(t, days: nil)!.kg, -3.9, accuracy: 1e-9)
        XCTAssertNil(TrendWeight.change(t, days: 90))                  // not enough history yet
    }

    func test_emptyAndTooShort() {
        XCTAssertTrue(TrendWeight.compute([], calendar: cal).isEmpty)
        let t = TrendWeight.compute([WeighIn(date: day(0), kg: 80)], calendar: cal)
        XCTAssertEqual(t.count, 1)
        XCTAssertNil(TrendWeight.weeklyRateKg(t))
        XCTAssertNil(TrendWeight.change(t, days: nil))
    }

    func test_unitRoundTripAndGoalAlignment() {
        XCTAssertEqual(WeightUnit.lb.fromKg(WeightUnit.lb.toKg(185)), 185, accuracy: 1e-9)
        XCTAssertEqual(GoalKind.lose.alignment(ofChangeKg: -0.6), .good)
        XCTAssertEqual(GoalKind.lose.alignment(ofChangeKg: 0.6), .bad)
        XCTAssertEqual(GoalKind.lose.alignment(ofChangeKg: 0.01), .neutral)
        XCTAssertEqual(GoalKind.gain.alignment(ofChangeKg: 0.6), .good)
        XCTAssertEqual(GoalKind.maintain.alignment(ofChangeKg: 0.2), .good)
        XCTAssertEqual(GoalKind.maintain.alignment(ofChangeKg: -1.2), .bad)
    }

    // MARK: lag on a steady cut (the real-data bug: trend sat 2-4 lb above the weigh-ins)

    private let cutKgPerDay = -1.2 * WeightUnit.kgPerLb / 7        // 1.2 lb/wk
    private func cutTruth(_ i: Int) -> Double { 95 + cutKgPerDay * Double(i) }
    private func lb(_ kg: Double) -> Double { WeightUnit.lb.fromKg(kg) }

    func test_cleanLinearCutStaysOnTheTrueLine() {
        let w = (0..<120).map { WeighIn(date: day($0), kg: cutTruth($0)) }
        let t = TrendWeight.compute(w, calendar: cal)
        let errs = (0..<120).map { lb(t[$0].trendKg - cutTruth($0)) }          // + = trend above the true line
        // Slope damping trades a little lag on a perfectly steady cut (≤0.9 lb, well inside daily scale noise)
        // for never overshooting the data. It must never run past the line.
        XCTAssertGreaterThan(errs.min()!, -0.3)
        XCTAssertLessThan(errs.max()!, 0.9)
        // A plain EWMA (the original filter) sits ~1.5 lb above the line: slope*(1-a)/a.
        XCTAssertGreaterThan(lb(abs(cutKgPerDay) * 9), 1.4)
        XCTAssertLessThan(errs[119], 0.9)
    }

    func test_noisyCutHasNoSystematicLag() {
        // 1.2 lb/wk with 1.3 lb of daily scale noise. Trend must not trail the scale: mean(scale - trend) ≈ 0.
        var rng = SeededRNG(s: 7)
        let w = (0..<120).map { WeighIn(date: day($0), kg: cutTruth($0) + gaussian(&rng, sd: 0.6)) }
        for dampen in [true, false] {
            let t = TrendWeight.compute(w, config: TrendConfig(dampenOutliers: dampen), calendar: cal)
            let last30 = t.suffix(30).compactMap { p in p.scaleKg.map { $0 - p.trendKg } }
            let meanGap = lb(last30.reduce(0, +) / Double(last30.count))
            // trend sits slightly ABOVE the scale (negative gap) on a steady cut, never below it: ≥ -1.0 and ≤ +0.3
            XCTAssertGreaterThan(meanGap, -1.0, "dampen=\(dampen)")         // old EWMA: -1.5 lb or worse
            XCTAssertLessThan(meanGap, 0.3, "dampen=\(dampen)")
            XCTAssertEqual(lb(TrendWeight.weeklyRateKg(t)!), -1.2, accuracy: 0.45, "dampen=\(dampen)")
        }
    }

    func test_dampeningDoesNotFightASustainedDecline() {
        var rng = SeededRNG(s: 11)
        let w = (0..<120).map { WeighIn(date: day($0), kg: cutTruth($0) + gaussian(&rng, sd: 0.6)) }
        let on = TrendWeight.compute(w, config: TrendConfig(dampenOutliers: true), calendar: cal)
        let off = TrendWeight.compute(w, config: TrendConfig(dampenOutliers: false), calendar: cal)
        let worst = (30..<120).map { abs(lb(on[$0].trendKg - off[$0].trendKg)) }.max()!
        XCTAssertLessThan(worst, 0.6)        // the clamp only touches isolated spikes; a decline is still followed
    }

    func test_isolatedSpikeClampedButConfirmedShiftFollowed() {
        // Flat at 80 for 40 days.
        let flat = (0..<40).map { WeighIn(date: day($0), kg: 80 + ($0 % 2 == 0 ? 0.15 : -0.15)) }
        // (a) one-day +3 kg spike, then straight back: barely moves the trend.
        let spike = TrendWeight.compute(flat + [WeighIn(date: day(40), kg: 83)] + (41..<50).map { WeighIn(date: day($0), kg: 80) }, calendar: cal)
        XCTAssertLessThan(spike[41].trendKg - 80, 0.2)
        XCTAssertLessThan(abs(spike[49].trendKg - 80), 0.25)
        // (b) the same +3 kg but it stays: the 2nd confirming weigh-in lifts the clamp and the trend follows.
        let shift = TrendWeight.compute(flat + (40..<52).map { WeighIn(date: day($0), kg: 83) }, calendar: cal)
        let step1 = shift[40].trendKg - shift[39].trendKg                // day 1: clamped
        let step2 = shift[41].trendKg - shift[40].trendKg                // day 2: confirmed, so not clamped
        XCTAssertLessThan(step1, 0.1)
        XCTAssertGreaterThan(step2, step1 * 3)
        XCTAssertGreaterThan(shift[51].trendKg - 80, 1.8)                // two weeks in it is well on its way
        XCTAssertGreaterThan(shift[51].trendKg, spike[51 - 2].trendKg + 1.5)
    }

    // MARK: stale data

    func test_carriedForwardDaysAreFlaggedAndBandWidens() {
        let w = (0..<40).map { WeighIn(date: day($0), kg: 80 + ($0 % 2 == 0 ? 0.3 : -0.3)) }
        let t = TrendWeight.compute(w, through: day(49), calendar: cal)
        XCTAssertEqual(t.count, 50)
        XCTAssertTrue(t[..<40].allSatisfy { !$0.isCarried })
        XCTAssertTrue(t[40...].allSatisfy { $0.isCarried && $0.scaleKg == nil })
        XCTAssertEqual(t[49].trendKg, t[39].trendKg, accuracy: 1e-12)    // held flat
        XCTAssertGreaterThan(t[49].band, t[39].band * 1.4)               // less sure the longer it's been
        XCTAssertEqual(TrendInsights.staleDays(t), 10)
    }

    func test_missedWeekDoesNotLookLikeAStall() {
        // Losing steadily, then no weigh-ins for 10 days: rate and flat-days must ignore the carried tail.
        let w = (0..<40).map { WeighIn(date: day($0), kg: 90 - Double($0) * 0.1) }
        let fresh = TrendWeight.compute(w, calendar: cal)
        let stale = TrendWeight.compute(w, through: day(49), calendar: cal)
        XCTAssertEqual(TrendWeight.weeklyRateKg(stale)!, TrendWeight.weeklyRateKg(fresh)!, accuracy: 1e-12)
        XCTAssertEqual(TrendInsights.flatDays(stale), TrendInsights.flatDays(fresh))
        let s = TrendInsights.sentence(points: stale, goal: nil, unit: .lb, now: day(49), calendar: cal)
        XCTAssertTrue(s.hasPrefix("Your last weigh-in was 10 days ago"), s)
        XCTAssertFalse(s.lowercased().contains("flat"))
    }

    // MARK: band

    func test_bandShowsTrendUncertaintyNotScaleNoise() {
        // 1.3 lb (0.6 kg) of scale noise: the band should be roughly ±0.5-1.5 lb, nowhere near the scale's ±8 lb spread.
        let t = TrendWeight.compute(noisySeries(), calendar: cal)
        let bandLb = lb(t.last!.band)
        XCTAssertGreaterThan(bandLb, 0.4)
        XCTAssertLessThan(bandLb, 1.5)
        XCTAssertLessThan(t.last!.band, t.last!.sigma * 1.5)             // far tighter than the scale noise itself
        XCTAssertEqual(TrendWeight.levelVarianceFactor(alpha: 1), 1, accuracy: 1e-9)
    }

    // MARK: no overshoot (trend must stay inside the dots)

    /// Average signed trend error (lb) over `window` across seeds. Negative = trend BELOW the truth (overshoot).
    private func meanBias(truth: (Int) -> Double, window: Range<Int>, seeds: ClosedRange<Int> = 1...20) -> Double {
        var sum = 0.0, n = 0.0
        for seed in seeds {
            var rng = SeededRNG(s: UInt64(seed))
            let w = (0..<120).map { WeighIn(date: day($0), kg: WeightUnit.lb.toKg(truth($0) + gaussian(&rng, sd: 1.3))) }
            let t = TrendWeight.compute(w, calendar: cal)
            for d in window { sum += lb(t[d].trendKg) - truth(d); n += 1 }
        }
        return sum / n
    }

    func test_declineThatLevelsOffDoesNotOvershootTheData() {
        // -1.2 lb/wk for 80 days, then flat. The learned slope must not drag the trend below the flat level.
        let truth: (Int) -> Double = { $0 < 80 ? 200 - 1.2 / 7 * Double($0) : 200 - 1.2 / 7 * 80 }
        XCTAssertGreaterThan(meanBias(truth: truth, window: 80..<105), -0.4)    // undamped Holt: -0.9
        XCTAssertGreaterThan(meanBias(truth: truth, window: 95..<120), -0.4)
    }

    func test_fastEarlyDropThenSlowerCutDoesNotOvershoot() {
        // 3 lb/wk (water) for two weeks, then 1 lb/wk. Undamped Holt ended ~1.7 lb past the data.
        let truth: (Int) -> Double = { $0 < 14 ? 200 - 3.0 / 7 * Double($0) : 194 - 1.0 / 7 * Double($0 - 14) }
        XCTAssertGreaterThan(meanBias(truth: truth, window: 14..<45), -0.6)
        XCTAssertLessThan(meanBias(truth: truth, window: 14..<45), 1.5)
    }

    func test_trendEndsInsideRecentDotsAfterALevelOff() {
        // The reported bug: trend finished ~1.5-2 lb below the recent weigh-ins. After the fix it ends within the dots.
        var rng = SeededRNG(s: 3)
        let truth: (Int) -> Double = { $0 < 80 ? 200 - 1.2 / 7 * Double($0) : 200 - 1.2 / 7 * 80 }
        let w = (0..<110).map { WeighIn(date: day($0), kg: WeightUnit.lb.toKg(truth($0) + gaussian(&rng, sd: 1.3))) }
        let t = TrendWeight.compute(w, calendar: cal)
        let recentRaw = w.suffix(10).map { lb($0.kg) }
        let lo = recentRaw.min()!, hi = recentRaw.max()!, mean = recentRaw.reduce(0, +) / 10
        XCTAssertGreaterThan(lb(t[109].trendKg), lo)
        XCTAssertLessThan(lb(t[109].trendKg), hi)
        XCTAssertEqual(lb(t[109].trendKg), mean, accuracy: 1.0)
    }

    func test_stepDropIsAbsorbedQuickly() {
        // 6 lb drops over 4 days and stays: confirmed-shift catch-up keeps the trend near the data within two weeks.
        let truth: (Int) -> Double = { d in d < 60 ? 200 : (d < 64 ? 200 - 1.5 * Double(d - 59) : 194) }
        XCTAssertEqual(meanBias(truth: truth, window: 75..<85), 0, accuracy: 0.9)
    }

    // MARK: rate sanity check

    func test_rateIsCheckedAgainstRegressionOfRawWeighIns() {
        for seed in 1...30 {
            var rng = SeededRNG(s: UInt64(seed))
            // cut, then level off: the shape where a lagging trend over-reports the rate
            let truth: (Int) -> Double = { $0 < 80 ? 200 - 1.2 / 7 * Double($0) : 200 - 1.2 / 7 * 80 }
            let w = (0..<96).map { WeighIn(date: day($0), kg: WeightUnit.lb.toKg(truth($0) + gaussian(&rng, sd: 1.3))) }
            let r = TrendWeight.rate(TrendWeight.compute(w, calendar: cal))!
            let reg = r.regressionKgPerWeek!, se = r.regressionSE!
            XCTAssertLessThanOrEqual(abs(r.kgPerWeek - reg), 1.5 * se + 1e-9, "seed \(seed)")      // never further than 1.5 se from the data
            XCTAssertEqual(r.kgPerWeek, min(max(r.trendKgPerWeek, reg - 1.5 * se), reg + 1.5 * se), accuracy: 1e-12)
        }
    }

    func test_rateUsesTheTrendWhenItAgreesWithTheData() {
        let w = (0..<60).map { WeighIn(date: day($0), kg: cutTruth($0)) }
        let r = TrendWeight.rate(TrendWeight.compute(w, calendar: cal))!
        XCTAssertFalse(r.pulledToData)
        XCTAssertEqual(r.kgPerWeek, r.trendKgPerWeek, accuracy: 1e-12)
        XCTAssertEqual(lb(r.kgPerWeek), -1.2, accuracy: 0.1)
        XCTAssertEqual(lb(r.regressionKgPerWeek!), -1.2, accuracy: 0.01)
    }

    func test_rateIsPulledBackWhenTheTrendRunsAwayFromTheData() {
        // Hand-built points: raw weigh-ins fall ~1 lb/wk, but the trend (as in the bug) fell ~2.7 lb/wk.
        let days = 15
        let pts: [TrendPoint] = (0..<days).map { (i: Int) -> TrendPoint in
            let x = Double(i)
            let wobble: Double = i % 2 == 0 ? 0.6 : -0.6
            let scaleLb: Double = 176 - 2.0 / 14 * x + wobble
            let trendLb: Double = 177.5 - 2.7 / 7 * x
            return TrendPoint(day: day(i), scaleKg: WeightUnit.lb.toKg(scaleLb), trendKg: WeightUnit.lb.toKg(trendLb), sigma: 0.6, trendSigma: 0.2)
        }
        let r = TrendWeight.rate(pts)!
        XCTAssertEqual(lb(r.trendKgPerWeek), -2.7, accuracy: 0.05)
        XCTAssertTrue(r.pulledToData)
        XCTAssertGreaterThan(lb(r.kgPerWeek), -2.0)                       // pulled well toward the ~-1 lb/wk the data show
        XCTAssertLessThan(lb(r.kgPerWeek), lb(r.regressionKgPerWeek!) + 1e-9)
    }
}

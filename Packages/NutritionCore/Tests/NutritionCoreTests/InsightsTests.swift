import XCTest
@testable import NutritionCore

final class InsightsTests: XCTestCase {
    private func series(_ f: (Int) -> Double, days: Int = 60) -> [TrendPoint] {
        TrendWeight.compute((0..<days).map { WeighIn(date: day($0), kg: f($0)) },
                            config: TrendConfig(dampenOutliers: false), calendar: cal)
    }
    private let now = day(59)

    func test_flatDays() {
        let t = series { $0 < 20 ? 85 - Double($0) * 0.1 : 83.1 }   // loses until day 19, then flat; the smoothed trend takes a while to settle
        XCTAssertGreaterThanOrEqual(TrendInsights.flatDays(t), 8)
        XCTAssertLessThan(TrendInsights.flatDays(t), 35)
        XCTAssertEqual(TrendInsights.flatDays(series { 85 - Double($0) * 0.2 }), 0)
    }

    func test_consistencyWeekAndStreaks() {
        // weighed days 0-9, skipped 10-11, 12-14, skip 15, 16 (today = 16 → last7 = 12,13,14,16 = 4)
        let days = Array(0...9) + [12, 13, 14, 16]
        let c = TrendInsights.consistency(days: days.map { day($0, hour: 8) }, today: day(16, hour: 20), calendar: cal)
        XCTAssertEqual(c.last7, 4)
        XCTAssertEqual(c.longest, 10)
        XCTAssertEqual(c.current, 1)
        // not weighed in yet today: streak still counts through yesterday
        let c2 = TrendInsights.consistency(days: (0...5).map { day($0) }, today: day(6), calendar: cal)
        XCTAssertEqual(c2.current, 6)
        XCTAssertEqual(c2.last7, 6)
        XCTAssertEqual(TrendInsights.consistency(days: [], today: day(0), calendar: cal), Consistency(last7: 0, current: 0, longest: 0))
    }

    func test_projection() {
        let today = day(0)
        // 185 lb -> 175 lb at -0.6 lb/wk
        let kg = { WeightUnit.lb.toKg($0) }
        guard case .onTrack(_, let days)? = TrendInsights.project(trendKg: kg(185), goalKg: kg(175), kind: .lose,
                                                                  rateKgPerWeek: kg(-0.6), today: today, calendar: cal) else { return XCTFail() }
        XCTAssertEqual(days, Int((10 / 0.6 * 7).rounded(.up)))
        XCTAssertEqual(TrendInsights.project(trendKg: kg(175), goalKg: kg(175), kind: .lose, rateKgPerWeek: 0, today: today, calendar: cal), .reached)
        XCTAssertEqual(TrendInsights.project(trendKg: kg(174), goalKg: kg(175), kind: .lose, rateKgPerWeek: 0, today: today, calendar: cal), .reached)
        XCTAssertEqual(TrendInsights.project(trendKg: kg(185), goalKg: kg(175), kind: .lose, rateKgPerWeek: kg(0.5), today: today, calendar: cal), .wrongDirection)
        XCTAssertEqual(TrendInsights.project(trendKg: kg(185), goalKg: kg(175), kind: .lose, rateKgPerWeek: 0.005, today: today, calendar: cal), .stalled)
        XCTAssertEqual(TrendInsights.project(trendKg: kg(185), goalKg: kg(175), kind: .lose, rateKgPerWeek: kg(-0.05), today: today, calendar: cal), .tooFar)
        XCTAssertNil(TrendInsights.project(trendKg: kg(185), goalKg: kg(185), kind: .maintain, rateKgPerWeek: 0, today: today, calendar: cal))
        XCTAssertEqual(TrendInsights.project(trendKg: kg(160), goalKg: kg(170), kind: .gain, rateKgPerWeek: kg(0.5), today: today, calendar: cal).map { if case .onTrack = $0 { 1 } else { 0 } }, 1)
    }

    func test_fuzzyDate() {
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 8))!
        func d(_ y: Int, _ m: Int, _ dd: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: dd))! }
        XCTAssertEqual(FuzzyDate.phrase(d(2026, 12, 3), relativeTo: now, calendar: cal), "early Dec")
        XCTAssertEqual(FuzzyDate.phrase(d(2026, 12, 15), relativeTo: now, calendar: cal), "mid Dec")
        XCTAssertEqual(FuzzyDate.phrase(d(2027, 3, 28), relativeTo: now, calendar: cal), "late Mar 2027")
    }

    func test_sentences() {
        let lb = WeightUnit.lb
        // empty / too short
        XCTAssertTrue(TrendInsights.sentence(points: [], goal: nil, unit: lb, now: now, calendar: cal).contains("first weigh-in"))
        XCTAssertTrue(TrendInsights.sentence(points: series({ _ in 85 }, days: 4), goal: nil, unit: lb, now: now, calendar: cal).contains("Keep weighing in"))
        // flat
        XCTAssertEqual(TrendInsights.sentence(points: series { _ in 85 }, goal: nil, unit: lb, now: now, calendar: cal), "Trend flat for 59 days.")
        // losing, with goal
        let kgPerDay = -0.6 * WeightUnit.kgPerLb / 7
        let losing = series({ 85 + kgPerDay * Double($0) }, days: 60)
        let goal = (kind: GoalKind.lose, kg: WeightUnit.lb.toKg(175))
        let s = TrendInsights.sentence(points: losing, goal: goal, unit: lb, now: now, calendar: cal)
        XCTAssertTrue(s.hasPrefix("Losing 0.6 lb/wk, on pace for 175 lb by "), s)
        // no goal
        XCTAssertEqual(TrendInsights.sentence(points: losing, goal: nil, unit: lb, now: now, calendar: cal), "Losing 0.6 lb/wk.")
        // wrong direction
        let w = TrendInsights.sentence(points: losing, goal: (GoalKind.gain, WeightUnit.lb.toKg(200)), unit: lb, now: now, calendar: cal)
        XCTAssertTrue(w.contains("away from your 200 lb goal"), w)
        // reached
        let r = TrendInsights.sentence(points: losing, goal: (GoalKind.lose, 200), unit: .kg, now: now, calendar: cal)
        XCTAssertTrue(r.hasPrefix("You've reached your goal"), r)
        // fractional goal keeps its decimal
        let frac = TrendInsights.sentence(points: losing, goal: (GoalKind.lose, WeightUnit.lb.toKg(174.5)), unit: lb, now: now, calendar: cal)
        XCTAssertTrue(frac.contains("174.5 lb"), frac)
        // kg units
        XCTAssertTrue(TrendInsights.sentence(points: losing, goal: nil, unit: .kg, now: now, calendar: cal).contains("kg/wk"))
    }

    func test_averages() {
        let pts = (0..<14).map { TrendPoint(day: day($0), scaleKg: $0 == 3 ? nil : Double($0), trendKg: 0) }
        let r = Averages.rolling(pts, days: 7)
        XCTAssertEqual(r.count, 14)
        XCTAssertEqual(r[6].value, (0 + 1 + 2 + 4 + 5 + 6) / 6.0, accuracy: 1e-12)   // missing day skipped, not zero
        let wk = Averages.weekly(pts, calendar: cal)
        XCTAssertEqual(wk.map(\.n).reduce(0, +), 13)
        XCTAssertTrue(wk.count >= 2 && zip(wk, wk.dropFirst()).allSatisfy { $0.weekStart < $1.weekStart })
    }

    /// "Trend flat for N days" next to a -0.3 lb/wk rate looked contradictory: the flat check looks at the last N days but the rate chip
    /// uses 14 days, which still contains the earlier drop. Whenever both are true, the sentence says so.
    func test_flatSentenceExplainsAPositive14DayRate() {
        var hits = 0
        for dropEnd in 12...24 {
            let t = series({ $0 < dropEnd ? 85 - Double($0) * 0.12 : 85 - Double(dropEnd) * 0.12 }, days: 36)
            let flat = TrendInsights.flatDays(t)
            guard flat >= 7, let rate = TrendWeight.weeklyRateKg(t), abs(rate) >= TrendWeight.steadyKgPerWeek else { continue }
            hits += 1
            let text = TrendInsights.sentence(points: t, goal: nil, unit: .lb, now: day(35), calendar: cal)
            XCTAssertTrue(text.contains("Trend flat for \(flat) days"), text)
            XCTAssertTrue(text.contains("14-day"), "flat for \(flat) days but the 14-day rate is \(rate) kg/wk and the sentence doesn't say why: \(text)")
        }
        XCTAssertGreaterThan(hits, 0, "the fixture never produced a flat trend with a non-flat 14-day rate")
    }
}

/// "No interruptions" rule: nothing the app says about a gap in weigh-ins may sound like a reprimand.
final class InsightsToneTests: XCTestCase {
    func test_staleWeighInSentenceIsNeutral() {
        let pts = TrendWeight.compute((0..<20).map { WeighIn(date: day($0), kg: 80) }, config: TrendConfig(), through: day(30), calendar: cal)
        let s = TrendInsights.sentence(points: pts, goal: nil, unit: .lb, now: day(30), calendar: cal).lowercased()
        XCTAssertTrue(s.contains("last weigh-in was"), s)
        for bad in ["no weigh-in", "on hold", "missed", "behind", "streak", "haven't", "should"] { XCTAssertFalse(s.contains(bad), "\(bad) in: \(s)") }
    }
}

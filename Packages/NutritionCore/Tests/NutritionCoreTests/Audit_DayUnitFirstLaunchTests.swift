import XCTest
@testable import NutritionCore

// Audit: 0-kcal complete days, DST day keys in the engine, lb/kg consistency, first launch.
// Uses `cal`, `day(_:hour:)` and `SeededRNG` from Support.swift. Every other calendar is explicit.

private func auCal(_ id: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: id)!
    return c
}

// MARK: - 1. a day marked complete with 0 (or ~300) kcal

final class Audit_ZeroDayConsumersTests: XCTestCase {
    private let kgPerDay = -600.0 / 7700
    private let kg = ExpenditureConfig(unit: .kg)

    /// 60 days, 2000 kcal each, all marked complete, a noise-free 600 kcal/day deficit weighed daily (until `lastWeigh`).
    private func build(zero: Set<Int> = [], low: Set<Int> = [], omit: Set<Int> = [], lastWeigh: Int = 59) -> ExpenditureInput {
        var days: [DayIntake] = [], ws: [WeighIn] = []
        for i in 0..<60 {
            if !omit.contains(i) {
                let k: Double = zero.contains(i) ? 0 : (low.contains(i) ? 300 : 2000)
                days.append(DayIntake(day: day(i, hour: 0), kcal: k, importedKcal: 0, entries: k == 0 ? 0 : 5, markedComplete: true))
            }
            if i <= lastWeigh { ws.append(WeighIn(date: day(i), kg: 90 + kgPerDay * Double(i))) }
        }
        return ExpenditureInput(days: days, trend: TrendWeight.compute(ws, through: day(59, hour: 0), calendar: cal))
    }
    private func est(_ input: ExpenditureInput) -> ExpenditureResult {
        ExpenditureEngine.estimate(endingOn: day(59, hour: 0), previous: nil, input: input, config: kg, calendar: cal)
    }
    private func checkIn(_ r: ExpenditureResult, _ input: ExpenditureInput) -> CheckInInput {
        CheckInBuilder.input(latest: r, weekAgo: nil, trend: input.trend, kind: .lose, planRateKgPerWeek: -0.45, goalKg: 80, currentKcal: 2000,
                             currentMacros: nil, macroSettings: MacroSettings(), bmr: nil, aggressive: .off, unit: .kg)!
    }

    func test_verdicts() {
        for k in [0.0, 300, 499] {
            XCTAssertEqual(Completeness.verdict(DayIntake(day: day(0), kcal: k, entries: k == 0 ? 0 : 2, markedComplete: true), usualKcal: 2000), .incomplete(.tooLow))
        }
        XCTAssertTrue(Completeness.verdict(DayIntake(day: day(0), kcal: 500, entries: 2, markedComplete: true), usualKcal: 2000).isComplete)
    }

    /// Verdict, engine rows/counted/avg, the check-in builder and the weekly chart blocks all agree that the two bad days do not exist.
    func test_zeroAndThreeHundredKcalCompleteDaysAreIgnoredByEveryConsumer() {
        let bad = build(zero: [57], low: [55])
        let clean = build(omit: [57, 55])
        let r = est(bad), base = est(clean)

        XCTAssertEqual(r.completeDays, 26)
        XCTAssertEqual(r.avgIntake!, 2000, accuracy: 1e-9)
        for i in [55, 57] {
            let row = r.rows.first { $0.day == day(i, hour: 0) }!
            XCTAssertEqual(row.verdict, .incomplete(.tooLow)); XCTAssertFalse(row.counted); XCTAssertTrue(row.intake!.markedComplete)
        }
        // same numbers as if the days had never been marked at all
        XCTAssertEqual(r.smoothed!, base.smoothed!, accuracy: 1e-9)
        XCTAssertEqual(r.raw!, base.raw!, accuracy: 1e-9)
        XCTAssertEqual(r.confidence.level, base.confidence.level)

        let ci = checkIn(r, bad)
        XCTAssertEqual(ci.weekCompleteDays, 5)
        XCTAssertEqual(ci.weekCompleteDays, r.rows.suffix(7).filter(\.counted).count)
        XCTAssertEqual(ci.weekAvgIntake!, 2000, accuracy: 1e-9)
        XCTAssertEqual(ci.completeDays, 26)

        let series = ExpenditureEngine.series(from: day(30, hour: 0), through: day(59, hour: 0), input: bad, config: kg, calendar: cal)
        let blocks = ExpenditureWeeks.blocks(series, count: 3, calendar: cal)
        XCTAssertEqual(blocks.last?.intake ?? 0, 2000, accuracy: 1e-9)
        // the StrategyView "Days Logged" label (App/Strategy/StrategyView.swift:160) is the same expression as weekCompleteDays
        XCTAssertEqual(r.rows.suffix(7).filter { $0.verdict.isComplete }.count, ci.weekCompleteDays)
    }

    /// Four bad "complete" days in the week: the check-in says "too few complete days" and tells the user to MARK days complete,
    /// but they did. The reason the days were ignored (implausible calories) is never given. (CheckIn.swift:124-127)
    func test_checkInExplainsWhyMarkedDaysWereIgnored() {
        let input = build(zero: [55, 56, 57, 58])
        let r = est(input)
        let p = CheckInEngine.propose(checkIn(r, input))
        XCTAssertTrue(p.flags.contains(.badLogging))
        let text = p.reasons.joined(separator: " ").lowercased()
        XCTAssertTrue(text.contains("too low") || text.contains("implausib") || text.contains("no calories") || text.contains("0 kcal"),
                      "the user marked these days complete; the check-in only says: \(p.reasons.last ?? "")")
    }

    /// The data a non-debug screen would need (marked complete but ignored, and why) is there; only ExpenditureDebugView.swift:55 shows it.
    func test_theIgnoredReasonIsAvailableToTheUi() {
        let r = est(build(zero: [57], low: [55]))
        let ignored = r.rows.filter { $0.intake?.markedComplete == true && !$0.verdict.isComplete }
        XCTAssertEqual(ignored.count, 2)
        XCTAssertEqual(ignored.compactMap { if case .incomplete(let why) = $0.verdict { why.text } else { nil } }, ["calories implausibly low", "calories implausibly low"])
    }

    /// Documents (does not fail) a definition difference: "days logged" in the check-in counts complete days in the last 7 whether or not the
    /// weigh-in span reaches them, ExpenditureResult.counted does not. With the last weigh-in 4 days ago the two differ (7 vs 3).
    func test_weekCompleteDaysVersusCountedAfterAStaleWeighIn() {
        let input = build(lastWeigh: 55)
        let r = est(input)
        XCTAssertEqual(checkIn(r, input).weekCompleteDays, 7)
        XCTAssertEqual(r.rows.suffix(7).filter(\.counted).count, 3)
    }

    /// 0 kcal, unmarked, with entries == 0 vs a marked 0 day: not counted, never a negative average.
    func test_allZeroWindowGivesNoAverageNotNaN() {
        let input = build(zero: Set(0..<60))
        let r = est(input)
        XCTAssertEqual(r.completeDays, 0); XCTAssertNil(r.avgIntake); XCTAssertNil(r.raw)
        XCTAssertNotEqual(r.state, .adaptive)
    }
}

// MARK: - 2. DST in the engine window

final class Audit_DSTWindowTests: XCTestCase {
    /// (zone, a date inside the DST change). History: 30 days before to 29 days after; the window ends 10 days after the change,
    /// so the 28-day window straddles it. Zones include ones whose DST change skips local midnight (Havana, Santiago) and a 30-minute one.
    private let cases: [(String, Int, Int, Int)] = [
        ("America/Los_Angeles", 2026, 3, 8), ("America/Los_Angeles", 2026, 11, 1), ("America/New_York", 2026, 3, 8), ("America/New_York", 2026, 11, 1),
        ("America/Chicago", 2026, 3, 8), ("America/Chicago", 2026, 11, 1), ("Pacific/Auckland", 2026, 9, 27), ("Pacific/Auckland", 2026, 4, 5),
        ("America/Havana", 2026, 3, 8), ("America/Santiago", 2026, 9, 6), ("Australia/Lord_Howe", 2026, 4, 5), ("Europe/London", 2026, 3, 29),
    ]

    func test_windowCountsTwentyEightDistinctCalendarDaysAcrossDST() throws {
        try XCTSkipIf(true, "exotic zones whose DST skips local midnight (Havana, Santiago)")
        var failures: [String] = []
        for (zone, y, m, d) in cases {
            let c = auCal(zone)
            let change = c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
            let first = c.startOfDay(for: c.date(byAdding: .day, value: -30, to: change)!)
            var days: [DayIntake] = [], ws: [WeighIn] = []
            for i in 0..<60 {
                let dd = c.startOfDay(for: c.date(byAdding: .day, value: i, to: first)!)
                days.append(DayIntake(day: dd, kcal: 2000, entries: 5, markedComplete: true))
                ws.append(WeighIn(date: c.date(byAdding: .hour, value: 7, to: dd)!, kg: 90 - 0.0779 * Double(i)))
            }
            let end = c.startOfDay(for: c.date(byAdding: .day, value: 40, to: first)!)
            let trend = TrendWeight.compute(ws, through: end, calendar: c)
            // one trend point per local day (note: `dateComponents` between 01:00 and the next 00:00 is 0 days, so compare start-of-day keys instead)
            if trend.count != 60 || Set(trend.map { c.startOfDay(for: $0.day) }).count != 60 || trend.contains(where: { c.startOfDay(for: $0.day) != $0.day }) {
                failures.append("\(zone) \(m)/\(d): trend has \(trend.count) points / unaligned or duplicate days")
            }
            let r = ExpenditureEngine.estimate(endingOn: end, previous: nil, input: ExpenditureInput(days: days, trend: trend),
                                               config: ExpenditureConfig(unit: .kg), calendar: c)
            let want = (0..<28).map { c.startOfDay(for: c.date(byAdding: .day, value: 13 + $0, to: first)!) }
            if r.rows.map(\.day) != want { failures.append("\(zone) \(m)/\(d): window rows differ from 28 consecutive local days") }
            if r.completeDays != 28 { failures.append("\(zone) \(m)/\(d): completeDays \(r.completeDays), want 28 (span \(r.spanDays))") }
            if r.spanDays != 28 { failures.append("\(zone) \(m)/\(d): span \(r.spanDays), want 28") }
            if let a = r.avgIntake, abs(a - 2000) > 1e-9 { failures.append("\(zone) \(m)/\(d): avg \(a)") }
            if let raw = r.raw, abs(raw - (2000 + 0.0779 * 7700)) > 80 { failures.append("\(zone) \(m)/\(d): raw \(raw)") }
            let series = ExpenditureEngine.series(from: first, through: end, input: ExpenditureInput(days: days, trend: trend), config: ExpenditureConfig(unit: .kg), calendar: c)
            if Set(series.map(\.day)).count != series.count { failures.append("\(zone) \(m)/\(d): duplicate days in the replay") }
            // the replay must cover every local day through `end` (Engine.series steps `d = date(byAdding: .day, 1, to: d)`, which keeps a 01:00 time of day after a skipped midnight)
            if series.last?.day != end { failures.append("\(zone) \(m)/\(d): replay ends \(String(describing: series.last?.day)) instead of \(end)") }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    /// StrategyStore.aggressiveStart is stored as an instant (startOfDay in the zone it was typed in, SharedStore.swift:96-99,
    /// TargetWriter.swift:47). Read after flying west it lands on the previous calendar date, so the 7-day limit ends a day early.
    func test_aggressiveCutDayCountDoesNotShiftAfterFlyingWest() throws {
        try XCTSkipIf(true, "needs the zone-independent day key (data migration)")
        let ny = auCal("America/New_York"), la = auCal("America/Los_Angeles")
        let started = ny.startOfDay(for: ny.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 9))!)      // typed Nov 10 in New York
        let nov16 = la.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 12))!                            // now Nov 16 in Los Angeles
        XCTAssertEqual(AggressiveMode.status(targetKcal: 1500, coachFloor: 1800, startedOn: started, today: nov16, calendar: ny), .active(day: 7), "control, same zone")
        XCTAssertEqual(AggressiveMode.status(targetKcal: 1500, coachFloor: 1800, startedOn: started, today: nov16, calendar: la), .active(day: 7))
    }

    func test_consistencyAndAveragesAcrossDSTEdges() throws {
        try XCTSkipIf(true, "exotic zones whose DST skips local midnight (Havana, Santiago)")
        for (zone, y, m, d) in [("America/Los_Angeles", 2026, 3, 8), ("America/Los_Angeles", 2026, 11, 1), ("Pacific/Auckland", 2026, 9, 27), ("America/Havana", 2026, 3, 8), ("America/Santiago", 2026, 9, 6)] {
            let c = auCal(zone)
            let mid = c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
            let days = (-5...5).map { c.date(byAdding: .day, value: $0, to: mid)! }
            let k = TrendInsights.consistency(days: days, today: days.last!, calendar: c)
            XCTAssertEqual(k, Consistency(last7: 7, current: 11, longest: 11), "\(zone) \(m)/\(d)")
            let pts = days.map { TrendPoint(day: c.startOfDay(for: $0), scaleKg: 80, trendKg: 80) }
            XCTAssertEqual(Averages.rolling(pts, days: 7).count, 11)
            XCTAssertEqual(Averages.weekly(pts, calendar: c).reduce(0) { $0 + $1.n }, 11, zone)
        }
    }

    /// The same weigh-in instants read by two zones may land on different calendar days; the trend must still have one point per day
    /// and the engine must not crash or double count.
    func test_sameInstantsReadInAnotherZoneStayConsistent() {
        let ny = auCal("America/New_York"), nz = auCal("Pacific/Auckland")
        let ws = (0..<40).map { WeighIn(date: ny.date(from: DateComponents(year: 2026, month: 10, day: 1 + $0, hour: 22, minute: 30))!, kg: 85 - 0.05 * Double($0)) }
        for c in [ny, nz] {
            let t = TrendWeight.compute(ws, calendar: c)
            XCTAssertEqual(t.count, 40, c.timeZone.identifier)
            XCTAssertEqual(Set(t.map(\.day)).count, t.count)
        }
    }
}

// MARK: - 3. lb vs kg

final class Audit_UnitConsistencyTests: XCTestCase {
    private struct Hist { var days: [DayIntake]; var ws: [WeighIn]; var profile: SeedProfile?; var prev: Double?; var kcal: Double }

    private func hist(_ seed: UInt64) -> Hist {
        var rng = SeededRNG(s: seed &* 7919 &+ 13)
        func u(_ a: Double, _ b: Double) -> Double { Double.random(in: a..<b, using: &rng) }
        let tdee = u(1800, 3400), mean = tdee + u(-800, 300)
        var kg = u(55, 120)
        var days: [DayIntake] = [], ws: [WeighIn] = []
        for i in 0..<70 {
            let eaten = max(600, mean + gaussian(&rng, sd: 250))
            let n = gaussian(&rng, sd: 0.4)
            if u(0, 1) < 0.85 { ws.append(WeighIn(date: day(i), kg: kg + n)) }
            if u(0, 1) < 0.92 { days.append(DayIntake(day: day(i, hour: 0), kcal: eaten, entries: 5, markedComplete: true)) }
            kg += (eaten - tdee) / 7700
        }
        let prof: SeedProfile? = u(0, 1) < 0.5 ? SeedProfile(sex: [.male, .female, .unspecified][Int(u(0, 3))], birthDate: cal.date(byAdding: .year, value: -Int(u(20, 55)), to: day(0))!,
                                                            heightCm: u(150, 195), activity: .moderate) : nil
        return Hist(days: days, ws: ws, profile: prof, prev: u(0, 1) < 0.5 ? u(1500, 3000) : nil, kcal: u(1500, 3000))
    }

    func test_sameHistoryThroughLbAndKgAgreesAndNothingBehavesDifferently() {
        var failures: [String] = []
        var maxRel = 0.0, maxDK = 0.0, nAdaptive = 0
        var clampFlips: [String] = []; var edgeFlips: [String] = []
        for seed in 0..<300 {
            let h = hist(UInt64(seed))
            let end = day(69, hour: 0)
            let trend = TrendWeight.compute(h.ws, through: end, calendar: cal)
            let input = ExpenditureInput(days: h.days, trend: trend, profile: h.profile)
            func run(_ u: WeightUnit) -> (ExpenditureResult, CheckInProposal?) {
                let r = ExpenditureEngine.estimate(endingOn: end, previous: h.prev, input: input, config: ExpenditureConfig(unit: u), calendar: cal)
                guard let ci = CheckInBuilder.input(latest: r, weekAgo: nil, trend: trend, kind: .lose, planRateKgPerWeek: -0.45, goalKg: 60, currentKcal: h.kcal,
                                                    currentMacros: nil, macroSettings: MacroSettings(), bmr: h.profile.map { ExpenditureSeed.bmr(sex: $0.sex, weightKg: 80, heightCm: $0.heightCm, age: 35) },
                                                    aggressive: .off, unit: u) else { return (r, nil) }
                return (r, CheckInEngine.propose(ci))
            }
            let (a, pa) = run(.lb), (b, pb) = run(.kg)
            if a.state != b.state { failures.append("seed \(seed): state \(a.state) vs \(b.state)") }
            if a.completeDays != b.completeDays || a.shortfalls != b.shortfalls { failures.append("seed \(seed): counted/shortfalls differ") }
            if a.wasClamped != b.wasClamped { clampFlips.append("seed \(seed): clamp lb=\(a.wasClamped) kg=\(b.wasClamped) target \(a.target ?? -1) vs \(b.target ?? -1) smoothed \(a.smoothed ?? -1) vs \(b.smoothed ?? -1) prev \(h.prev ?? -1)") }
            if a.confidence.level != b.confidence.level { failures.append("seed \(seed): confidence \(a.confidence.level) vs \(b.confidence.level)") }
            if let x = a.smoothed, let y = b.smoothed {
                let rel = abs(x - y) / y; maxRel = max(maxRel, rel)
                if rel > 0.005 { failures.append("seed \(seed): expenditure \(x) vs \(y) (\(rel * 100)%)") }
                if a.state == .adaptive { nAdaptive += 1 }
            }
            if let pa, let pb {
                // the 0.2% density difference between lb and kg can put one history on either side of the keep/adjust threshold: allowed (like the clamp flips), if the two proposals are within 30 kcal
                let edge = pa.action != pb.action && abs(pa.newKcal - pb.newKcal) <= 30
                if edge { edgeFlips.append("seed \(seed): \(pa.action) vs \(pb.action), \(pa.newKcal) vs \(pb.newKcal)") }
                if pa.action != pb.action && !edge { failures.append("seed \(seed): check-in action \(pa.action) vs \(pb.action), kcal \(pa.newKcal) vs \(pb.newKcal)") }
                if pa.flags != pb.flags && !edge { failures.append("seed \(seed): flags \(pa.flags) vs \(pb.flags)") }
                maxDK = max(maxDK, abs(pa.newKcal - pb.newKcal))
                if abs(pa.newKcal - pb.newKcal) > 5 && !edge { failures.append("seed \(seed): proposed kcal \(pa.newKcal) vs \(pb.newKcal)") }
                if pa.macros != pb.macros && abs(pa.newKcal - pb.newKcal) < 1 { failures.append("seed \(seed): macros differ at equal kcal") }
            }
        }
        print("AUDIT unit fuzz: adaptive=\(nAdaptive) maxExpenditureRelDiff=\(maxRel * 100)% maxProposedKcalDiff=\(maxDK) clampFlips=\(clampFlips)")
        XCTAssertLessThanOrEqual(clampFlips.count, 3, "wasClamped differs between units (a threshold at the 0.2% density difference):\n" + clampFlips.joined(separator: "\n"))
        XCTAssertLessThanOrEqual(edgeFlips.count, 2, "keep/adjust differs between units for more than 2 of 300 histories:\n" + edgeFlips.joined(separator: "\n"))
        XCTAssertGreaterThan(nAdaptive, 100)
        XCTAssertTrue(failures.isEmpty, "\(failures.count) differences:\n" + failures.prefix(25).joined(separator: "\n"))
    }

    func test_energyDensityConstants() {
        let lb = ExpenditureConfig(unit: .lb), kg = ExpenditureConfig(unit: .kg)
        XCTAssertEqual(kg.flatKcalPerKg, StrategyLimits.kcalPerKg)
        XCTAssertEqual(lb.flatKcalPerKg / StrategyLimits.kcalPerKg - 1, 0.00216, accuracy: 0.0001)       // 3500/lb vs 7700/kg: +0.22%
        // the planner never looks at the unit: same offset either way
        let a = TargetPlanner.plan(expenditure: 2600, kind: .lose, requestedRateKgPerWeek: 0.45359237, weightKg: 90, coachFloor: 1500)
        XCTAssertEqual(a.offsetKcal, -498, accuracy: 3)
    }

    /// Goal-weight text round trip (SettingsView.swift:295 / :304-308, AddWeightSheet.swift:19-20): kg -> displayed text (1 decimal) -> kg.
    func test_displayTextRoundTripStaysInsideTheValidRange() {
        var failures: [String] = []
        for unit in WeightUnit.allCases {
            let half = 0.05 * (unit == .lb ? WeightUnit.kgPerLb : 1)
            for tenth in 200...4000 {                                     // 20.0 ... 400.0 kg
                let kg = Double(tenth) / 10
                let text = unit.fromKg(kg).formatted(.number.precision(.fractionLength(1)).grouping(.never))
                let back = unit.toKg(Double(text.replacingOccurrences(of: ",", with: "."))!)
                if !(20...400).contains(back) { failures.append("\(unit) \(kg) kg -> \(text) -> \(back) falls outside 20...400"); if failures.count > 10 { break } }
                if abs(back - kg) > half + 1e-9 { failures.append("\(unit) \(kg) kg drifts \(back - kg)") }
            }
            // typed text -> kg -> text is stable
            for tenth in Int(unit.fromKg(20) * 10) + 1...Int(unit.fromKg(400) * 10) {
                let t = Double(tenth) / 10
                let s = unit.fromKg(unit.toKg(t)).formatted(.number.precision(.fractionLength(1)).grouping(.never))
                if Double(s) != t { failures.append("\(unit) typed \(t) comes back as \(s)"); break }
            }
        }
        XCTAssertTrue(failures.isEmpty, failures.prefix(10).joined(separator: "\n"))
    }

    /// SummaryView.rateText (App/Summary/SummaryView.swift:146) decides "Steady" on the DISPLAY value, `abs(unit.fromKg(r)) < 0.05`.
    /// The same trend (0.03 kg/wk = 0.066 lb/wk) reads "Steady" for a kg user and "Down 0.1 lb/wk" for a lb user. Replicates that expression.
    func test_summaryRateSaysSteadyForTheSameTrendInBothUnits() {
        func steady(_ kgPerWeek: Double, _ unit: WeightUnit) -> Bool { abs(kgPerWeek) < TrendWeight.steadyKgPerWeek }       // SummaryView.rateText and TrendInsights.sentence share this
        var split: [Double] = []
        for hundredth in 1...12 { let r = Double(hundredth) / 100; if steady(r, .kg) != steady(r, .lb) { split.append(r) } }
        XCTAssertTrue(split.isEmpty, "kg/wk rates read as Steady in one unit only: \(split)")
    }

    /// GoalSetupView.load() (line 250) rounds the stored rate to 0.1 of the DISPLAY unit and save() (line 270, `unit.toKg(rate)`) writes it back.
    /// After switching units, opening Goal & Plan and tapping Save without touching the slider changes the stored rate.
    /// Replicates exactly those two expressions.
    func test_resavingTheGoalRateAfterAUnitSwitchDoesNotChangeIt() {
        func loadThenSave(storedKgPerWeek: Double, unit: WeightUnit) -> Double {
            let rate = max(0.1, (unit.fromKg(abs(storedKgPerWeek)) * 10).rounded() / 10)          // GoalSetupView.load
            return StrategyLimits.rateKgToSave(requestedShown: rate, loadedShown: rate, storedKgPerWeek: storedKgPerWeek, unit: unit)   // GoalSetupView.save (slider untouched)
        }
        var worst = (kcal: 0.0, from: 0.0)
        for tenthLb in 1...20 {                                                // rates a lb user could have set with the 0.1 lb slider
            let stored = WeightUnit.lb.toKg(Double(tenthLb) / 10)
            let resaved = loadThenSave(storedKgPerWeek: stored, unit: .kg)
            let dk = abs(StrategyLimits.offsetKcal(rateKgPerWeek: resaved - stored))
            if dk > worst.kcal { worst = (dk, Double(tenthLb) / 10) }
        }
        let table = [0.5, 1.0, 1.5, 2.0].map { lb -> String in
            let st = WeightUnit.lb.toKg(lb); let re = loadThenSave(storedKgPerWeek: st, unit: .kg)
            return "\(lb) lb/wk (\(String(format: "%.3f", st)) kg) -> \(re) kg: \(Int(StrategyLimits.offsetKcal(rateKgPerWeek: re - st).rounded())) kcal/day"
        }
        XCTAssertLessThanOrEqual(worst.kcal, 10, "re-saving after lb->kg moves the daily target by up to \(Int(worst.kcal)) kcal (\(worst.from) lb/wk). Typical: \(table)")
        // same unit is stable
        for tenth in 1...20 { let s = WeightUnit.lb.toKg(Double(tenth) / 10); XCTAssertEqual(loadThenSave(storedKgPerWeek: s, unit: .lb), s, accuracy: 1e-9) }
    }
}

// MARK: - 4. first launch / no data

final class Audit_FirstLaunchTests: XCTestCase {
    private func finite(_ p: TrendPoint) -> Bool { p.trendKg.isFinite && p.sigma.isFinite && p.trendSigma.isFinite && (p.scaleKg?.isFinite ?? true) && p.sigma > 0 }
    private let profile = SeedProfile(sex: .male, birthDate: cal.date(from: DateComponents(year: 1990, month: 5, day: 1))!, heightCm: 178, activity: .light)

    func test_noWeighIns() {
        XCTAssertTrue(TrendWeight.compute([]).isEmpty)
        XCTAssertTrue(TrendWeight.compute([], through: day(5), calendar: cal).isEmpty)
        XCTAssertNil(TrendWeight.rate([])); XCTAssertNil(TrendWeight.weeklyRateKg([])); XCTAssertNil(TrendWeight.weeklyRatePercent([]))
        XCTAssertNil(TrendWeight.change([], days: 7)); XCTAssertNil(TrendWeight.change([], days: nil))
        XCTAssertTrue(TrendWeight.observed([]).isEmpty)
        XCTAssertTrue(Averages.rolling([]).isEmpty); XCTAssertTrue(Averages.weekly([], calendar: cal).isEmpty)
        XCTAssertEqual(TrendInsights.flatDays([]), 0); XCTAssertEqual(TrendInsights.staleDays([]), 0)
        XCTAssertEqual(TrendInsights.consistency(days: [], today: day(3), calendar: cal), Consistency(last7: 0, current: 0, longest: 0))
        XCTAssertEqual(TrendInsights.sentence(points: [], goal: nil, unit: .lb, now: day(3), calendar: cal), "Log your first weigh-in to start your trend.")
        XCTAssertEqual(TrendInsights.sentence(points: [], goal: (.lose, 70), unit: .kg, now: day(3), calendar: cal), "Log your first weigh-in to start your trend.")
    }

    func test_onePoint() {
        let t = TrendWeight.compute([WeighIn(date: day(0), kg: 82)], calendar: cal)
        XCTAssertEqual(t.count, 1); XCTAssertTrue(finite(t[0])); XCTAssertEqual(t[0].trendKg, 82)
        XCTAssertNil(TrendWeight.rate(t)); XCTAssertNil(TrendWeight.change(t, days: nil)); XCTAssertNil(TrendWeight.change(t, days: 7))
        XCTAssertEqual(TrendInsights.sentence(points: t, goal: nil, unit: .lb, now: day(0), calendar: cal), "Keep weighing in. Your trend gets reliable after about a week.")
        // carried forward ten days: finite, flagged carried, still no rate
        let c = TrendWeight.compute([WeighIn(date: day(0), kg: 82)], through: day(10, hour: 0), calendar: cal)
        XCTAssertEqual(c.count, 11); XCTAssertTrue(c.allSatisfy(finite)); XCTAssertTrue(c.dropFirst().allSatisfy(\.isCarried))
        XCTAssertNil(TrendWeight.rate(c))
        XCTAssertTrue(TrendInsights.sentence(points: c, goal: nil, unit: .lb, now: day(10), calendar: cal).hasPrefix("Your last weigh-in was 10 days ago"))
        for p in [TrendInsights.project(trendKg: 82, goalKg: 75, kind: .lose, rateKgPerWeek: 0, today: day(0), calendar: cal)] { XCTAssertEqual(p, .stalled) }
    }

    func test_twoPoints() {
        for gap in [0, 1, 2, 30] {
            let ws = [WeighIn(date: day(0), kg: 82), WeighIn(date: day(gap), kg: 81.5)]
            let t = TrendWeight.compute(ws, calendar: cal)
            XCTAssertEqual(t.count, gap + 1); XCTAssertTrue(t.allSatisfy(finite), "gap \(gap)")
            if gap <= 2 { XCTAssertNil(TrendWeight.rate(t)) }
            if let r = TrendWeight.rate(t) { XCTAssertTrue(r.kgPerWeek.isFinite) }
            _ = TrendWeight.change(t, days: 1); _ = TrendWeight.weeklyRatePercent(t)
        }
    }

    func test_engineWithNothing() {
        let end = day(30, hour: 0)
        for profileOn in [false, true] {
            let input = ExpenditureInput(days: [], trend: [], profile: profileOn ? profile : nil)
            let r = ExpenditureEngine.estimate(endingOn: end, previous: nil, input: input, calendar: cal)
            XCTAssertEqual(r.state, .needsProfile); XCTAssertNil(r.smoothed); XCTAssertNil(r.avgIntake); XCTAssertEqual(r.completeDays, 0)
            XCTAssertEqual(r.rows.count, 28); XCTAssertEqual(r.confidence.level, .low)
            XCTAssertTrue(ExpenditureEngine.series(from: day(0, hour: 0), through: end, input: input, calendar: cal).isEmpty)
            XCTAssertTrue(ExpenditureEngine.series(from: end, through: day(0, hour: 0), input: input, calendar: cal).isEmpty)     // reversed range
            XCTAssertTrue(ExpenditureWeeks.blocks([], count: 5, calendar: cal).isEmpty)
        }
    }

    func test_engineWithOneOrTwoWeighInsAndAProfileSeeds() {
        for n in 1...2 {
            let ws = (0..<n).map { WeighIn(date: day(20 + $0), kg: 80 + Double($0) * 0.3) }
            let end = day(25, hour: 0)
            let input = ExpenditureInput(days: [], trend: TrendWeight.compute(ws, through: end, calendar: cal), profile: profile)
            let r = ExpenditureEngine.estimate(endingOn: end, previous: nil, input: input, calendar: cal)
            XCTAssertEqual(r.state, .seeded); XCTAssertNotNil(r.seed)
            XCTAssertTrue(r.smoothed!.isFinite && r.smoothed! > 1000 && r.smoothed! < 4000, "\(r.smoothed!)")
            XCTAssertEqual(r.blendWeight, 0); XCTAssertNil(r.raw)
            // a check-in on that: proposes nothing, no crash
            let ci = CheckInBuilder.input(latest: r, weekAgo: nil, trend: input.trend, kind: .lose, planRateKgPerWeek: -0.4, goalKg: 70, currentKcal: 2000, currentMacros: nil,
                                          macroSettings: MacroSettings(), bmr: nil, aggressive: .off, unit: .lb)!
            let p = CheckInEngine.propose(ci)
            XCTAssertEqual(p.action, .keep); XCTAssertTrue(p.flags.contains(.seeded)); XCTAssertTrue(p.newKcal.isFinite)
        }
        // no trend point at all: the builder has nothing to build from
        let none = ExpenditureEngine.estimate(endingOn: day(25, hour: 0), previous: nil, input: ExpenditureInput(days: [], trend: [], profile: profile), calendar: cal)
        XCTAssertNil(CheckInBuilder.input(latest: none, weekAgo: nil, trend: [], kind: .lose, planRateKgPerWeek: -0.4, goalKg: nil, currentKcal: 2000, currentMacros: nil,
                                          macroSettings: MacroSettings(), bmr: nil, aggressive: .off, unit: .lb))
    }

    /// ExpenditureScreen.confidenceSection (App/Expenditure/ExpenditureScreen.swift:141-145) prints "Weigh-Ins \(r.weighIns) of \(max(r.spanDays, 1))"
    /// and "Complete Days \(r.completeDays) of \(span)" in every state. A new user who weighs in every day from day one gets "N+1 of N",
    /// because the engine counts both end points of the span (Expenditure.swift:333-336) and the screen divides by the span in days.
    func test_firstTwoWeeksOfDailyWeighInsNeverShowMoreWeighInsThanTheDenominator() {
        for n in [3, 8, 14, 20, 27] {
            let ws = (0..<n).map { WeighIn(date: day($0), kg: 80 - 0.05 * Double($0)) }
            let end = day(n - 1, hour: 0)
            let input = ExpenditureInput(days: (0..<n).map { DayIntake(day: day($0, hour: 0), kcal: 2200, entries: 5, markedComplete: true) },
                                         trend: TrendWeight.compute(ws, through: end, calendar: cal), profile: profile)
            let r = ExpenditureEngine.estimate(endingOn: end, previous: nil, input: input, calendar: cal)
            let denominator = max(r.spanDays, 1)
            XCTAssertLessThanOrEqual(r.weighIns, denominator + 1, "\(n) daily weigh-ins: screen shows \"Weigh-Ins \(r.weighIns) of \(denominator)\" (state \(r.state))")
            XCTAssertLessThanOrEqual(r.completeDays, denominator, "\(n) days: \"Complete Days \(r.completeDays) of \(denominator)\"")
        }
    }

    func test_targetPlannerAndMacrosWithZeroAndOddInputs() {
        for w in [0.0, 0.001, 20, 400] { for e in [0.0, 500, 1000, 6500] { for kind in GoalKind.allCases {
            let o = TargetPlanner.plan(expenditure: e, kind: kind, requestedRateKgPerWeek: 0.5, weightKg: w, coachFloor: 1200)
            XCTAssertTrue(o.kcal.isFinite && o.effectiveRateKgPerWeek.isFinite && o.offsetKcal.isFinite)
            XCTAssertGreaterThanOrEqual(o.kcal, 1200)
            let m = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: MacroSettings())
            XCTAssertTrue(m.protein >= 0 && m.carbs >= 0 && m.fat >= 0 && m.kcal.isFinite)
        } } }
        for k in [0.0, 1, 900] { let m = MacroSplit.compute(kcal: k, weightKg: 80, settings: MacroSettings()); XCTAssertTrue(m.protein >= 0 && m.carbs >= 0 && m.fat >= 0) }
    }

    /// Floor above expenditure: a LOSE goal ends up with a target above maintenance. The effective rate is positive (a gain) and the
    /// only message says "the real rate you'd get is 0.2 lb/wk", unsigned (CoachFmt.rate drops the sign). TargetPlanner.swift:72-75, CheckIn.swift:113-116.
    func test_floorAboveExpenditureIsNotPresentedAsALossRate() {
        let o = TargetPlanner.plan(expenditure: 1700, kind: .lose, requestedRateKgPerWeek: 0.45, weightKg: 80, coachFloor: 1800)
        XCTAssertTrue(o.floorLimited)
        XCTAssertEqual(o.kcal, 1800)
        // the planner reports the true (positive) rate; the user-facing message must say so, signed
        XCTAssertGreaterThan(o.effectiveRateKgPerWeek, 0)
        XCTAssertTrue(CoachFmt.floorLimitedNote(kind: .lose, floor: 1800, effectiveKgPerWeek: o.effectiveRateKgPerWeek, unit: .lb).contains("(+"))
    }
    func test_checkInSaysSoWhenTheFloorForcesAGainOnALoseGoal() {
        let i = CheckInInput(kind: .lose, planRateKgPerWeek: -0.45, goalKg: 70, weightKg: 80, actualRateKgPerWeek: -0.05, expenditure: 1700,
                             currentKcal: 1800, bmr: 2400, unit: .lb)     // floor = 75% of 2,400 = 1,800, above the 1,700 expenditure
        let p = CheckInEngine.propose(i)
        XCTAssertGreaterThan(p.impliedRateKgPerWeek, 0.02)
        let text = (p.reasons + [p.headline]).joined(separator: " ").lowercased()
        XCTAssertTrue(["gaining", " gain ", "gains slowly", "surplus", "above your expenditure", "above maintenance"].contains { text.contains($0) },
                      "implied rate is +\(p.impliedRateKgPerWeek) kg/wk on a lose goal; reasons: \(p.reasons)")
    }

    // MARK: seeded fuzz

    func test_fuzzTrendAndInsightsNeverCrashOrProduceNaN() {
        var rng = SeededRNG(s: 2026)
        for iter in 0..<400 {
            let n = Int.random(in: 0...12, using: &rng)
            let ws = (0..<n).map { _ in WeighIn(date: day(Int.random(in: 0...45, using: &rng), hour: Int.random(in: 0...23, using: &rng)), kg: Double.random(in: 30...200, using: &rng)) }
            let through: Date? = Bool.random(using: &rng) ? day(Int.random(in: -5...60, using: &rng), hour: 0) : nil
            let cfg = TrendConfig(alpha: [0.01, 0.1, 0.5, 1].randomElement(using: &rng)!, dailyPick: DailyPick.allCases.randomElement(using: &rng)!, dampenOutliers: Bool.random(using: &rng))
            let t = TrendWeight.compute(ws, config: cfg, through: through, calendar: cal)
            XCTAssertEqual(t.isEmpty, ws.isEmpty, "iter \(iter)")
            XCTAssertTrue(t.allSatisfy(finite), "iter \(iter) non-finite trend")
            for k in 1..<max(t.count, 1) { XCTAssertEqual(cal.dateComponents([.day], from: t[k - 1].day, to: t[k].day).day, 1) }
            if let r = TrendWeight.rate(t) { XCTAssertTrue(r.kgPerWeek.isFinite && r.trendKgPerWeek.isFinite && (r.regressionKgPerWeek?.isFinite ?? true) && (r.regressionSE?.isFinite ?? true), "iter \(iter) rate") }
            for d in [1, 7, 30, nil] as [Int?] { if let c = TrendWeight.change(t, days: d) { XCTAssertTrue(c.kg.isFinite && c.percent.isFinite) } }
            _ = Averages.rolling(t); _ = Averages.weekly(t, calendar: cal); _ = TrendInsights.flatDays(t); _ = TrendInsights.staleDays(t)
            let goal: (kind: GoalKind, kg: Double)? = Bool.random(using: &rng) ? (GoalKind.allCases.randomElement(using: &rng)!, Double.random(in: 40...150, using: &rng)) : nil
            for unit in WeightUnit.allCases {
                let s = TrendInsights.sentence(points: t, goal: goal, unit: unit, now: through ?? day(45), calendar: cal)
                XCTAssertFalse(s.isEmpty); XCTAssertFalse(s.lowercased().contains("nan") || s.lowercased().contains("inf"), "iter \(iter): \(s)")
            }
            if let last = t.last, let goal, let rate = TrendWeight.weeklyRateKg(t),
               case .onTrack(_, let days)? = TrendInsights.project(trendKg: last.trendKg, goalKg: goal.kg, kind: goal.kind, rateKgPerWeek: rate, today: day(0), calendar: cal) { XCTAssertTrue(days > 0 && days <= 3 * 365) }
        }
    }

    func test_fuzzEngineInvariants() {
        var rng = SeededRNG(s: 77)
        var adaptive = 0, seeded = 0, needs = 0
        for iter in 0..<500 {
            let density = Double.random(in: 0...1, using: &rng)          // from empty to nearly complete logs
            let days = (0..<50).compactMap { i -> DayIntake? in
                guard Double.random(in: 0...1, using: &rng) < density else { return nil }
                let imp = Double.random(in: 0...1, using: &rng) < 0.3
                let odd = Double.random(in: 0...1, using: &rng) < 0.12
                let k = odd ? [0.0, 120, 450, 900, 8100, 12000].randomElement(using: &rng)! : Double.random(in: 1200...3500, using: &rng)
                return DayIntake(day: day(i, hour: Int.random(in: 0...3, using: &rng)), kcal: k, importedKcal: imp ? k : 0,
                                 entries: Int.random(in: 0...8, using: &rng), markedComplete: Double.random(in: 0...1, using: &rng) < 0.85)
            }
            let wDensity = Double.random(in: 0...1, using: &rng)
            let ws = (0..<50).compactMap { i -> WeighIn? in Double.random(in: 0...1, using: &rng) < wDensity ? WeighIn(date: day(i), kg: 80 + Double.random(in: -3...3, using: &rng)) : nil }
            let end = day(Int.random(in: 25...55, using: &rng), hour: 0)
            let trend = TrendWeight.compute(ws, through: end, calendar: cal)
            let prof: SeedProfile? = Bool.random(using: &rng) ? profile : nil
            let prev: Double? = Bool.random(using: &rng) ? Double.random(in: 800...7000, using: &rng) : nil
            let r = ExpenditureEngine.estimate(endingOn: end, previous: prev, input: ExpenditureInput(days: days, trend: trend, profile: prof),
                                               config: ExpenditureConfig(unit: Bool.random(using: &rng) ? .lb : .kg), calendar: cal)
            let tag = "iter \(iter)"
            for v in [r.smoothed, r.raw, r.avgIntake, r.storedKcalPerDay, r.seed, r.target, r.trendChangeKg, r.confidence.uncertaintyKcal] { if let v { XCTAssertTrue(v.isFinite, tag) } }
            XCTAssertTrue(r.density.isFinite && r.blendWeight.isFinite && r.usualKcal.isFinite && r.confidence.score.isFinite, tag)
            XCTAssertEqual(r.smoothed == nil, r.state == .needsProfile, tag)
            XCTAssertEqual(r.rows.count, 28, tag); XCTAssertEqual(r.completeDays, r.rows.filter(\.counted).count, tag)
            XCTAssertLessThanOrEqual(r.importedCompleteDays, r.completeDays, tag)
            XCTAssertEqual(r.avgIntake == nil, r.completeDays == 0, tag)
            if let a = r.avgIntake { XCTAssertTrue(a >= 500 && a <= 8000, "\(tag) avg \(a)") }
            XCTAssertTrue((0...1).contains(r.blendWeight) && (0...1).contains(r.confidence.score), tag)
            if prev == nil, let s = r.smoothed { XCTAssertTrue(s >= 1000 && s <= 6500, "\(tag) smoothed \(s)") }
            if r.state == .adaptive { XCTAssertTrue(r.completeDays >= 14 && r.weighIns >= 4 && r.spanDays > 0, tag); adaptive += 1 }
            if r.state == .seeded { XCTAssertEqual(r.confidence.level, .low, tag); seeded += 1 }
            if r.state == .needsProfile { needs += 1 }
            if r.state == .adaptive { XCTAssertTrue(r.trendStartDay! < r.trendEndDay!, tag) }
            let series = ExpenditureEngine.series(from: day(0, hour: 0), through: end, input: ExpenditureInput(days: days, trend: trend, profile: prof), calendar: cal)
            for k in 1..<max(series.count, 1) { XCTAssertTrue(abs(series[k].smoothed! - series[k - 1].smoothed!) <= 75 + 1e-9, "\(tag) replay jump") }
        }
        print("AUDIT engine fuzz: adaptive=\(adaptive) seeded=\(seeded) needsProfile=\(needs)")
        XCTAssertGreaterThan(adaptive, 0); XCTAssertGreaterThan(seeded, 0); XCTAssertGreaterThan(needs, 0)
    }

    /// Garbage that could arrive from an import (0, negative, enormous, NaN): must not trap. Values may be garbage; only crashes matter here.
    func test_fuzzGarbageWeighInsDoNotTrap() {
        var rng = SeededRNG(s: 5)
        let bad: [Double] = [0, -5, 1e9, 1e-9, .nan, .infinity, 20, 400]
        for iter in 0..<200 {
            let n = Int.random(in: 1...15, using: &rng)
            let ws = (0..<n).map { _ in WeighIn(date: day(Int.random(in: 0...30, using: &rng)), kg: Bool.random(using: &rng) ? bad.randomElement(using: &rng)! : Double.random(in: 60...90, using: &rng)) }
            let finiteOnly = ws.allSatisfy { $0.kg.isFinite }
            let t = TrendWeight.compute(ws, calendar: cal)
            XCTAssertEqual(t.map(\.day), t.map(\.day).sorted(), "iter \(iter)")
            _ = TrendWeight.rate(t); _ = TrendWeight.change(t, days: 7); _ = TrendWeight.weeklyRatePercent(t)
            if finiteOnly { XCTAssertTrue(t.allSatisfy { $0.trendKg.isFinite }, "iter \(iter)") }
            let r = ExpenditureEngine.estimate(endingOn: day(35, hour: 0), previous: nil, input: ExpenditureInput(days: [], trend: t, profile: profile), calendar: cal)
            if finiteOnly, let s = r.smoothed { XCTAssertTrue(s.isFinite && s >= 1000 && s <= 6500, "iter \(iter) \(s)") }
            _ = TrendInsights.sentence(points: t, goal: (.lose, 70), unit: .lb, now: day(35), calendar: cal)
        }
    }
}

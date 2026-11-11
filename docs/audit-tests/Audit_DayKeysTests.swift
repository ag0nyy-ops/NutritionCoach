import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

// Audit: day keys across time zones and DST (scenario 2) and first launch through the builder (scenario 4).
// Synthetic data, in-memory container, explicit calendars. Never calls FoodRepository.log/quickAdd/copy (they can write to Health);
// entries are built directly. FoodRepository.setComplete is used because it is exactly what the Food Log toggle calls.

private func auCal(_ id: String) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: id)!
    return c
}
private func auDate(_ c: Calendar, _ y: Int, _ m: Int, _ d: Int, hour: Int = 12, minute: Int = 0) -> Date {
    c.date(from: DateComponents(year: y, month: m, day: d, hour: hour, minute: minute))!
}
private func ymd(_ c: Calendar, _ d: Date) -> [Int] {
    let x = c.dateComponents([.year, .month, .day], from: d); return [x.year!, x.month!, x.day!]
}

private let auZones = ["America/Los_Angeles", "America/New_York", "America/Chicago", "Pacific/Auckland", "UTC"]

@MainActor final class Audit_DayKeysTests: XCTestCase {
    private var container: ModelContainer?
    private func ctx() throws -> ModelContext { let c = try SharedStore.makeContainer(inMemory: true); container = c; return c.mainContext }

    /// A Quick Add style entry (no food), as `FoodRepository.quickAdd` would build it, but without the Health hook.
    @discardableResult
    private func addEntry(_ c: ModelContext, kcal: Double, at ts: Date, calendar: Calendar) -> LogEntry {
        let e = LogEntry(food: nil, grams: 0, meal: .lunch, timestamp: ts, calendar: calendar)
        e.quickAdd = Nutrition(kcal: kcal, protein: 0, carbs: 0, fat: 0)
        c.insert(e)
        return e
    }

    /// What `DayLog` (App/Food/FoodLogView.swift:72) does: `day == startOfDay(selected day in the current calendar)`.
    private func foodLogCount(_ c: ModelContext, _ cal: Calendar, _ y: Int, _ m: Int, _ d: Int) -> Int {
        let day = cal.startOfDay(for: auDate(cal, y, m, d))
        return (try? c.fetchCount(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == day }))) ?? -1
    }

    // MARK: control: one zone, every DST edge

    func test_sameZone_dstEdgeDaysKeepOneKeyPerDay() throws {
        let cases: [(String, [Int])] = [
            ("America/Los_Angeles", [2026, 3, 8]), ("America/Los_Angeles", [2026, 11, 1]),
            ("America/New_York", [2026, 3, 8]), ("America/New_York", [2026, 11, 1]),
            ("Pacific/Auckland", [2026, 9, 27]), ("Pacific/Auckland", [2026, 4, 5]),
        ]
        var failures: [String] = []
        for (zone, ymd3) in cases {
            let c = try ctx(); let cal = auCal(zone)
            for h in [0, 3, 12, 23] { addEntry(c, kcal: 100, at: auDate(cal, ymd3[0], ymd3[1], ymd3[2], hour: h, minute: 30), calendar: cal) }
            try c.save()
            let n = foodLogCount(c, cal, ymd3[0], ymd3[1], ymd3[2])
            if n != 4 { failures.append("\(zone) \(ymd3): Food Log shows \(n)/4") }
            FoodRepository.setComplete(true, day: auDate(cal, ymd3[0], ymd3[1], ymd3[2], hour: 1), context: c, calendar: cal)
            FoodRepository.setComplete(true, day: auDate(cal, ymd3[0], ymd3[1], ymd3[2], hour: 22), context: c, calendar: cal)
            let st = try c.fetch(FetchDescriptor<DayStatus>())
            if st.count != 1 { failures.append("\(zone) \(ymd3): \(st.count) DayStatus rows") }
            let days = ExpenditureBuilder.dayIntakes(entries: try c.fetch(FetchDescriptor<LogEntry>()).map { ($0.day, $0.nutrition.kcal, false) },
                                                     completeDays: Set(st.map(\.day)), calendar: cal)
            if days.count != 1 || days[0].kcal != 400 || !days[0].markedComplete { failures.append("\(zone) \(ymd3): builder gave \(days)") }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    // MARK: write in one zone, read in another

    /// An entry logged on Nov 10 (written in zone W) must show on exactly one day of the Food Log in zone R (the user looks at the
    /// days around it). Today it shows on none: the stored key is the instant of W's midnight, the query wants R's midnight.
    func test_foodLogShowsAnEntryAfterTheTimeZoneChanges() throws {
        var failures: [String] = []
        for w in auZones { for r in auZones where w != r {
            let c = try ctx(); let wc = auCal(w), rc = auCal(r)
            addEntry(c, kcal: 500, at: auDate(wc, 2026, 11, 10), calendar: wc); try c.save()
            let shown = (8...12).map { foodLogCount(c, rc, 2026, 11, $0) }.reduce(0, +)
            if shown != 1 { failures.append("\(w) -> \(r): visible on \(shown) days") }
        } }
        XCTAssertTrue(failures.isEmpty, "entries that vanish from the Food Log after a zone change:\n" + failures.joined(separator: "\n"))
    }

    /// The expenditure builder re-normalises with the reader's calendar. The calendar date of a day must not move.
    func test_builderKeepsTheCalendarDateAfterTheTimeZoneChanges() throws {
        var failures: [String] = []
        for w in auZones { for r in auZones where w != r {
            let c = try ctx(); let wc = auCal(w), rc = auCal(r)
            let e = addEntry(c, kcal: 500, at: auDate(wc, 2026, 11, 10), calendar: wc)
            let days = ExpenditureBuilder.dayIntakes(entries: [(e.day, 500, false)], completeDays: [], calendar: rc)
            if days.count != 1 || ymd(rc, days[0].day) != [2026, 11, 10] { failures.append("\(w) -> \(r): \(days.map { ymd(rc, $0.day) })") }
        } }
        XCTAssertTrue(failures.isEmpty, "days that shifted in the builder:\n" + failures.joined(separator: "\n"))
    }

    /// Same calendar date, logged in two zones (breakfast in New York, dinner after flying to Los Angeles): one day, not two.
    func test_oneCalendarDateLoggedInTwoZonesIsOneDayInTheBuilder() throws {
        let c = try ctx(); let ny = auCal("America/New_York"), la = auCal("America/Los_Angeles")
        let a = addEntry(c, kcal: 600, at: auDate(ny, 2026, 11, 10, hour: 8), calendar: ny)
        let b = addEntry(c, kcal: 1400, at: auDate(la, 2026, 11, 10, hour: 19), calendar: la)
        let days = ExpenditureBuilder.dayIntakes(entries: [(a.day, 600, false), (b.day, 1400, false)], completeDays: [], calendar: la)
        XCTAssertEqual(days.count, 1, "Nov 10 split into \(days.map { ymd(la, $0.day) })")
        XCTAssertEqual(days.first?.kcal, 2000)
    }

    /// `ExpenditureBuilder.dayIntakes`: `completeDays.contains(d)` (line 50) tests the RAW set against the re-normalised day.
    /// A complete flag written in one zone is therefore dropped in any other, even where the date did not move.
    func test_completeFlagSurvivesTheTimeZoneChange() throws {
        var failures: [String] = []
        for w in auZones { for r in auZones where w != r {
            let c = try ctx(); let wc = auCal(w), rc = auCal(r)
            let e = addEntry(c, kcal: 2000, at: auDate(wc, 2026, 11, 10), calendar: wc)
            FoodRepository.setComplete(true, day: auDate(wc, 2026, 11, 10), context: c, calendar: wc)
            let flags = Set(try c.fetch(FetchDescriptor<DayStatus>(predicate: #Predicate { $0.isComplete })).map(\.day))   // as ExpenditureModel.refresh
            let days = ExpenditureBuilder.dayIntakes(entries: [(e.day, 2000, false)], completeDays: flags, calendar: rc)
            let marked = days.filter(\.markedComplete)
            if marked.isEmpty { failures.append("\(w) -> \(r): complete flag lost, days=\(days.map { (ymd(rc, $0.day), $0.markedComplete) })") }
        } }
        XCTAssertTrue(failures.isEmpty, "complete flags lost by the builder:\n" + failures.joined(separator: "\n"))
    }

    /// Toggling "Day complete" for the same calendar date from two zones must update one row, not stack a second one.
    func test_toggleFromTwoZonesDoesNotDuplicateTheDayStatus() throws {
        let c = try ctx(); let ny = auCal("America/New_York"), la = auCal("America/Los_Angeles")
        FoodRepository.setComplete(true, day: auDate(ny, 2026, 11, 10), context: c, calendar: ny)
        FoodRepository.setComplete(false, day: auDate(la, 2026, 11, 10), context: c, calendar: la)
        let rows = try c.fetch(FetchDescriptor<DayStatus>())
        XCTAssertEqual(rows.count, 1, "Nov 10 has \(rows.count) DayStatus rows: \(rows.map { $0.isComplete })")
    }

    /// `TargetWriter.write` replaces "the target for this day" by matching `effectiveFrom == startOfDay(now)` (TargetWriter.swift:28-33).
    /// Written from two zones on the same calendar date it stacks two rows, and `baseTarget(on:)` (App/Strategy/StrategyState.swift:59,
    /// "latest effectiveFrom wins") then returns whichever zone's midnight is LATER as an instant, not whichever write was later.
    func test_sameDateTargetWrittenFromTwoZonesTheLaterWriteWins() throws {
        let c = try ctx(); let la = auCal("America/Los_Angeles"), ny = auCal("America/New_York")
        let m = MacroTargets(protein: 150, carbs: 200, fat: 60)
        TargetWriter.write(kcal: 2000, macros: m, source: "plan", effectiveFrom: auDate(la, 2026, 11, 10, hour: 9), context: c, calendar: la)       // first write
        TargetWriter.write(kcal: 2100, macros: m, source: "checkin", effectiveFrom: auDate(ny, 2026, 11, 10, hour: 18), context: c, calendar: ny)    // later write, same date
        let rows = try c.fetch(FetchDescriptor<DailyTarget>())
        XCTAssertEqual(rows.count, 1, "stacked rows: \(rows.map { ($0.kcal, $0.source) })")
        // the App's `baseTarget(on:)` expression, read in New York on Nov 10
        let day = ny.startOfDay(for: auDate(ny, 2026, 11, 10))
        let inForce = rows.filter { $0.effectiveFrom <= day.addingTimeInterval(86_399) }.max { $0.effectiveFrom < $1.effectiveFrom }
        XCTAssertEqual(inForce?.kcal, 2100, "target in force is \(inForce?.kcal ?? 0) from '\(inForce?.source ?? "")'")
    }

    /// The whole pipeline as `ExpenditureModel.refresh` runs it (App/Expenditure/ExpenditureModel.swift:19-31): 60 days logged and marked
    /// complete in New York, then the phone is in another zone. Same data, same "today": the engine must count the same days.
    func test_relocatingTheTimeZoneDoesNotEraseTheExpenditureHistory() throws {
        let c = try ctx(); let ny = auCal("America/New_York")
        var ws: [WeighIn] = []
        for i in 0..<60 {
            let d = ny.date(byAdding: .day, value: i, to: auDate(ny, 2026, 9, 11, hour: 12))!
            addEntry(c, kcal: 2000, at: d, calendar: ny)
            FoodRepository.setComplete(true, day: d, context: c, calendar: ny)
            ws.append(WeighIn(date: ny.date(bySettingHour: 7, minute: 0, second: 0, of: d)!, kg: 90 - 0.078 * Double(i)))
        }
        try c.save()
        let now = auDate(ny, 2026, 11, 10)                         // 17:00Z: Nov 10 in New York, Los Angeles and Chicago alike
        func counted(_ cal: Calendar) throws -> Int {
            let entries = try c.fetch(FetchDescriptor<LogEntry>())
            let flags = Set(try c.fetch(FetchDescriptor<DayStatus>(predicate: #Predicate { $0.isComplete })).map(\.day))
            let src = ExpenditureSource(days: ExpenditureBuilder.dayIntakes(entries: entries.map { ($0.day, $0.nutrition.kcal, $0.isImported) }, completeDays: flags, calendar: cal),
                                        weighIns: ws, bodyFat: [], lean: [], profile: nil, trendConfig: TrendConfig(), unit: .kg)
            return ExpenditureBuilder.snapshot(src, now: now, calendar: cal).latest?.completeDays ?? 0
        }
        let home = try counted(ny)
        XCTAssertEqual(home, 28, "control: same zone should count the full 28-day window")
        for zone in ["America/Los_Angeles", "America/Chicago"] {
            XCTAssertEqual(try counted(auCal(zone)), home, "same data read in \(zone)")
        }
    }
}

// MARK: - scenario 4 through the builder

final class Audit_FirstLaunchBuilderTests: XCTestCase {
    private let cal = auCal("America/Chicago")
    private let now = auDate(auCal("America/Chicago"), 2026, 11, 10)
    private let profile = SeedProfile(sex: .female, birthDate: Date(timeIntervalSince1970: 631_152_000), heightCm: 165, activity: .light)

    private func empty(profile: SeedProfile? = nil, weighIns: [WeighIn] = [], days: [DayIntake] = [], unit: WeightUnit = .lb) -> ExpenditureSource {
        ExpenditureSource(days: days, weighIns: weighIns, bodyFat: [], lean: [], profile: profile, trendConfig: TrendConfig(), unit: unit)
    }

    func test_emptySourceNeverCrashesAndHasNoEstimate() {
        for unit in WeightUnit.allCases {
            let s = ExpenditureBuilder.snapshot(empty(unit: unit), now: now, calendar: cal)
            XCTAssertTrue(s.series.isEmpty); XCTAssertNil(s.latest); XCTAssertNil(s.weekAgo); XCTAssertNil(s.weeklyChange); XCTAssertTrue(s.trend.isEmpty)
            let p = ExpenditureBuilder.snapshot(empty(profile: profile, unit: unit), now: now, calendar: cal)
            XCTAssertTrue(p.series.isEmpty, "a profile alone has no weight to seed from")
        }
        XCTAssertTrue(ExpenditureBuilder.dayIntakes(entries: [], completeDays: [], calendar: cal).isEmpty)
        XCTAssertTrue(ExpenditureBuilder.composition(bodyFat: [], lean: [], trend: [], calendar: cal).isEmpty)
    }

    /// Goal setup inserts the first WeightEntry at `.now`. The trend runs through yesterday, so on day one there is no estimate yet.
    /// (GoalSetupView computes its own seed for the first targets, so this is expected, but pin it down.)
    func test_firstWeighInTodayGivesNoSnapshotUntilTomorrow() {
        let today = [WeighIn(date: now, kg: 80)]
        let s = ExpenditureBuilder.snapshot(empty(profile: profile, weighIns: today), now: now, calendar: cal)
        XCTAssertTrue(s.series.isEmpty)
        XCTAssertEqual(s.trend.count, 1)
        let tomorrow = ExpenditureBuilder.snapshot(empty(profile: profile, weighIns: today), now: cal.date(byAdding: .day, value: 1, to: now)!, calendar: cal)
        XCTAssertEqual(tomorrow.latest?.state, .seeded)
        let k = tomorrow.latest!.smoothed!
        XCTAssertTrue(k > 1200 && k < 3500, "seed \(k)")
    }

    func test_oneAndTwoWeighInsWithAProfileSeedWithoutNaN() {
        for n in 1...2 {
            let ws = (0..<n).map { WeighIn(date: cal.date(byAdding: .day, value: -3 + $0, to: now)!, kg: 80 + Double($0) * 0.2) }
            let s = ExpenditureBuilder.snapshot(empty(profile: profile, weighIns: ws), now: now, calendar: cal)
            XCTAssertEqual(s.latest?.state, .seeded, "\(n) weigh-ins")
            for r in s.series { XCTAssertTrue(r.smoothed!.isFinite && r.confidence.score.isFinite && r.blendWeight.isFinite) }
            XCTAssertEqual(s.latest?.confidence.level, .low)
        }
    }
}

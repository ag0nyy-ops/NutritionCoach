import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

// Undo-path regression tests, now against CheckInApply.
// Tests assert the CORRECT behaviour; a failing test here is a confirmed bug. Synthetic data, in-memory SwiftData only.
// Anything written to SharedStore.defaults is saved in setUp and restored in tearDown.

private let auditKeys = [SettingsKey.lastTrendKg, SettingsKey.profileSex, SettingsKey.profileBirth, SettingsKey.profileHeightCm,
                         SettingsKey.profileActivity, SettingsKey.aggressiveStart, SettingsKey.strategySchedule, SettingsKey.weightUnit]

@MainActor class CheckInDefaultsCase: XCTestCase {
    private var saved: [String: Any] = [:]
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    /// Fixed "now": Tue 2026-11-10 15:00 UTC.
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 15))! }
    var today: Date { cal.startOfDay(for: now) }
    func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: today)! }

    override func setUp() {
        super.setUp()
        saved = [:]
        for k in auditKeys { if let v = SharedStore.defaults.object(forKey: k) { saved[k] = v } }
        for k in auditKeys { SharedStore.defaults.removeObject(forKey: k) }
    }
    override func tearDown() {
        for k in auditKeys { if let v = saved[k] { SharedStore.defaults.set(v, forKey: k) } else { SharedStore.defaults.removeObject(forKey: k) } }
        super.tearDown()
    }

    func ctx() throws -> (ModelContainer, ModelContext) { let c = try SharedStore.makeContainer(inMemory: true); return (c, c.mainContext) }
}


// MARK: - Undo paths. The view now calls CheckInApply, so these test the real code.

/// Same shape as the view's calls; only `now`/`calendar` are injected so tests are deterministic.
@MainActor private struct UndoReplica {
    let ctx: ModelContext; let cal: Calendar; let now: Date; let floor: Double

    func targets() -> [DailyTarget] { ((try? ctx.fetch(FetchDescriptor<DailyTarget>())) ?? []).sorted { $0.effectiveFrom < $1.effectiveFrom } }
    /// Collection.baseTarget(on:) from App/Strategy/StrategyState.swift
    func baseTarget() -> DailyTarget? { targets().filter { $0.effectiveFrom <= now.addingTimeInterval(86_399) }.max { $0.effectiveFrom < $1.effectiveFrom } }

    func applyTarget(_ c: CheckIn, kcal: Double, macros: MacroTargets, source: String, typed: Bool) {
        CheckInApply.apply(c, kcal: kcal, macros: macros, source: source, typed: typed, coachFloor: floor, old: baseTarget(), context: ctx, today: now, calendar: cal)
    }
    func dietBreak(_ c: CheckIn, kcal: Double, days: Int, weightKg: Double = 80) {
        let macros = MacroSplit.compute(kcal: kcal, weightKg: weightKg, settings: MacroSettings())
        let floorMacros = MacroSplit.compute(kcal: floor, weightKg: weightKg, settings: MacroSettings())
        CheckInApply.dietBreak(c, kcal: kcal, macros: macros, days: days, returnKcal: floor, returnMacros: floorMacros, coachFloor: floor, old: baseTarget(), context: ctx, today: now, calendar: cal)
    }
    func undo(_ c: CheckIn) { CheckInApply.undo(c, coachFloor: floor, context: ctx, today: now, calendar: cal) }
}

@MainActor final class CheckInUndoTests: CheckInDefaultsCase {
    private let macros = MacroTargets(protein: 180, carbs: 200, fat: 70)
    private let floor = 1900.0

    private func seed(_ ctx: ModelContext, kcal: Double, daysAgo: Int, source: String = "plan", macros m: MacroTargets? = nil) -> DailyTarget {
        let m = m ?? macros
        let t = DailyTarget(effectiveFrom: day(-daysAgo), kcal: kcal, protein: m.protein, carbs: m.carbs, fat: m.fat); t.source = source
        ctx.insert(t); try? ctx.save(); return t
    }
    private func checkIn(_ ctx: ModelContext, oldKcal: Double) -> CheckIn {
        let c = CheckIn(date: day(-2), oldExpenditure: 2600, newExpenditure: 2600, oldKcal: oldKcal, newKcal: oldKcal, trendKg: 85); ctx.insert(c); return c
    }
    private func assertSame(_ a: DailyTarget?, _ b: (kcal: Double, p: Double, c: Double, f: Double, src: String), file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a?.kcal, b.kcal, file: file, line: line); XCTAssertEqual(a?.protein, b.p, file: file, line: line)
        XCTAssertEqual(a?.carbs, b.c, file: file, line: line); XCTAssertEqual(a?.fat, b.f, file: file, line: line); XCTAssertEqual(a?.source, b.src, file: file, line: line)
    }
    private func assertNothingUnder900(_ r: UndoReplica, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(r.targets().allSatisfy { $0.kcal >= 900 }, "a target under 900 exists", file: file, line: line)
    }

    func test_acceptThenUndoRestoresTheTarget() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2100, daysAgo: 5, source: "plan")
        let ci = checkIn(ctx, oldKcal: 2100)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.applyTarget(ci, kcal: 1950, macros: MacroTargets(protein: 180, carbs: 160, fat: 70), source: "checkin", typed: false)
        XCTAssertEqual(r.baseTarget()?.kcal, 1950)
        r.undo(ci)
        assertSame(r.baseTarget(), (2100, 180, 200, 70, "plan"))
        XCTAssertNil(ci.accepted); XCTAssertNil(ci.appliedTargetID)
        assertNothingUnder900(r)
    }

    func test_dietBreakThenUndoRestoresTargetAndRemovesBothBreakRows() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2100, daysAgo: 5, source: "plan")
        let ci = checkIn(ctx, oldKcal: 2100)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.dietBreak(ci, kcal: 2700, days: 3)
        XCTAssertEqual(r.targets().count, 3)                                    // original, break row (today), return-to-floor row (+3)
        r.undo(ci)
        assertSame(r.baseTarget(), (2100, 180, 200, 70, "plan"))
        XCTAssertFalse(r.targets().contains { $0.source == "dietBreak" }, "diet-break row survived Undo")
        XCTAssertFalse(r.targets().contains { $0.effectiveFrom > today }, "return-to-floor row survived Undo")
        assertNothingUnder900(r)
    }

    /// dietBreak writes the post-break row at today+days with TargetWriter.write, which REPLACES any row already on that day
    /// (a phase boundary, a typed target). Undo then deletes that row via appliedTargetID. The pre-existing row is lost for good.
    func test_dietBreakUndoDoesNotDestroyAScheduledRowOnTheReturnDay() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2100, daysAgo: 5, source: "plan")
        let phaseRow = DailyTarget(effectiveFrom: day(3), kcal: 2300, protein: 190, carbs: 250, fat: 70); phaseRow.source = "phase"
        ctx.insert(phaseRow); try ctx.save()
        let ci = checkIn(ctx, oldKcal: 2100)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.dietBreak(ci, kcal: 2700, days: 3)
        r.undo(ci)
        let onReturnDay = r.targets().filter { $0.effectiveFrom == day(3) }
        XCTAssertEqual(onReturnDay.count, 1, "the target that was scheduled for \(day(3)) is gone after diet break + Undo")
        XCTAssertEqual(onReturnDay.first?.kcal, 2300)
        XCTAssertEqual(onReturnDay.first?.source, "phase")
    }

    /// Same hole without the diet break's return row: a same-day pre-existing target keeps its content but the row id changes, fine.
    func test_acceptOnADayThatAlreadyHasATargetThenUndoRestoresIt() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2200, daysAgo: 0, source: "manual")
        let ci = checkIn(ctx, oldKcal: 2200)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.applyTarget(ci, kcal: 2050, macros: MacroTargets(protein: 180, carbs: 180, fat: 70), source: "checkin", typed: false)
        XCTAssertEqual(r.targets().count, 1)
        r.undo(ci)
        XCTAssertEqual(r.targets().count, 1)
        assertSame(r.baseTarget(), (2200, 180, 200, 70, "manual"))
    }

    /// Accept, undo, accept again: no leaked rows.
    func test_acceptUndoAcceptDoesNotLeakRows() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2100, daysAgo: 5)
        let ci = checkIn(ctx, oldKcal: 2100)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.applyTarget(ci, kcal: 1950, macros: macros, source: "checkin", typed: false); r.undo(ci)
        r.applyTarget(ci, kcal: 1950, macros: macros, source: "checkin", typed: false)
        XCTAssertEqual(r.targets().count, 2)
        r.undo(ci)
        assertSame(r.baseTarget(), (2100, 180, 200, 70, "plan"))
        XCTAssertEqual(r.targets().filter { $0.effectiveFrom == today }.count, 1)
    }

    /// Check-in accepted while aggressive mode was on (day 4 of 7). Accept clears the counter; Undo puts the old below-floor
    /// target back but restarts the counter at day 1, so the 7-day cap can be restarted indefinitely (accept, undo, accept, undo...).
    func test_undoOfACheckInMadeDuringAggressiveModeKeepsTheOriginalStart() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        let start = day(-3)
        _ = seed(ctx, kcal: 1500, daysAgo: 3, source: "manual")
        StrategyStore.aggressiveStart = start
        let ci = checkIn(ctx, oldKcal: 1500)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.applyTarget(ci, kcal: 1900, macros: macros, source: "checkin", typed: false)     // back to the floor
        XCTAssertNil(StrategyStore.aggressiveStart)
        r.undo(ci)
        XCTAssertEqual(r.baseTarget()?.kcal, 1500)
        XCTAssertEqual(StrategyStore.aggressiveStart, start, "aggressive counter was restarted at \(String(describing: StrategyStore.aggressiveStart)) instead of \(start)")
    }

    /// Tweak a check-in to a typed below-floor number (starts aggressive mode), then Undo: target goes back above the floor but the
    /// counter is never cleared (undo writes with TargetWriter.write, not writeManual).
    func test_undoOfABelowFloorTweakEndsAggressiveMode() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2100, daysAgo: 5)
        XCTAssertNil(StrategyStore.aggressiveStart)
        let ci = checkIn(ctx, oldKcal: 2100)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.applyTarget(ci, kcal: 1500, macros: MacroTargets(protein: 180, carbs: 100, fat: 50), source: "manual", typed: true)
        XCTAssertEqual(StrategyStore.aggressiveStart, today)
        r.undo(ci)
        XCTAssertEqual(r.baseTarget()?.kcal, 2100)
        XCTAssertNil(StrategyStore.aggressiveStart, "aggressiveStart still set after Undo restored a 2,100 target")
    }

    /// Consequence of the stale counter above: nine days later the user types a below-floor number for the first time and it is
    /// already "past the 7-day limit".
    func test_staleCounterFromUndoDoesNotExpireALaterAggressiveCut() throws {
        let (c, ctx) = try ctx(); withExtendedLifetime(c) {}
        _ = seed(ctx, kcal: 2100, daysAgo: 5)
        let ci = checkIn(ctx, oldKcal: 2100)
        let r = UndoReplica(ctx: ctx, cal: cal, now: now, floor: floor)
        r.applyTarget(ci, kcal: 1500, macros: MacroTargets(protein: 180, carbs: 100, fat: 50), source: "manual", typed: true)
        r.undo(ci)
        let later = cal.date(byAdding: .day, value: 9, to: now)!
        TargetWriter.writeManual(kcal: 1500, protein: 180, carbs: 100, fat: 50, coachFloor: floor, context: ctx, today: later, calendar: cal)
        let status = AggressiveMode.status(targetKcal: 1500, coachFloor: floor, startedOn: StrategyStore.aggressiveStart, today: later, calendar: cal)
        XCTAssertEqual(status, .active(day: 1))
    }

}

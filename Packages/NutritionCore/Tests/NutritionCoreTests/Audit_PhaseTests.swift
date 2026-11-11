import XCTest
@testable import NutritionCore

// Phase audit. Tests assert the CORRECT behaviour; a failure is a confirmed bug.
// Fixed dates and explicit calendars only.

final class AuditPhaseTests: XCTestCase {
    private func calendar(_ tz: String) -> Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: tz)!; return c
    }
    private lazy var utc = calendar("UTC")
    private func date(_ c: Calendar, _ y: Int, _ m: Int, _ d: Int) -> Date { c.date(from: DateComponents(year: y, month: m, day: d))! }

    // MARK: projection: goal on the wrong side of the current weight

    /// A cut whose target weight is ABOVE today's weight: the goal is already reached, weight should hold. Instead
    /// `next = max(g, min(kg, g))` snaps the projection UP to the goal on day one (PhasePlan.projection, Phases.swift:72).
    func test_cutWithGoalAboveCurrentWeightNeverProjectsAGain() {
        let p = [DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 4, rateKgPerWeek: -0.5, goalKg: 85)]
        let pts = PhasePlan.projection(p, today: date(utc, 2026, 11, 10), currentKg: 80, calendar: utc)
        XCTAssertLessThanOrEqual(pts.map(\.kg).max()!, 80 + 1e-9, "projection of a cut rises to \(pts.map(\.kg).max()!) kg from 80 kg")
    }

    /// A bulk whose target is BELOW today's weight: projection drops to the goal instead of holding.
    func test_bulkWithGoalBelowCurrentWeightNeverProjectsALoss() {
        let p = [DietPhase(kind: .leanBulk, start: date(utc, 2026, 11, 10), weeks: 4, rateKgPerWeek: 0.2, goalKg: 75)]
        let pts = PhasePlan.projection(p, today: date(utc, 2026, 11, 10), currentKg: 80, calendar: utc)
        XCTAssertGreaterThanOrEqual(pts.map(\.kg).min()!, 80 - 1e-9, "projection of a bulk falls to \(pts.map(\.kg).min()!) kg from 80 kg")
    }

    /// Regression guard: a goal on the correct side is honoured (this already passes).
    func test_cutStopsAtItsGoalWhenGoalIsBelowCurrentWeight() {
        let p = [DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 12, rateKgPerWeek: -0.5, goalKg: 78)]
        let pts = PhasePlan.projection(p, today: date(utc, 2026, 11, 10), currentKg: 80, calendar: utc)
        XCTAssertEqual(pts.last!.kg, 78, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(pts.map(\.kg).min()!, 78 - 1e-9)
    }

    // MARK: projection range, overlaps, zero weeks

    /// Overlapping phases (the UI warns but still saves them): the projection ends at the LAST-STARTING phase's end,
    /// cutting off a longer phase that began earlier.
    func test_projectionCoversTheLatestEndingPhase() {
        let a = DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 12)
        let b = DietPhase(kind: .maintain, start: date(utc, 2026, 11, 17), weeks: 1)
        let pts = PhasePlan.projection([a, b], today: date(utc, 2026, 11, 10), currentKg: 80, calendar: utc)
        XCTAssertGreaterThanOrEqual(pts.last!.day, a.end(calendar: utc), "projection stops \(pts.last!.day), the cut runs to \(a.end(calendar: utc))")
    }

    func test_zeroWeekPhaseDoesNotCrashAndIsFlagged() {
        let z = DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 0)
        XCTAssertNil(PhasePlan.active([z], on: date(utc, 2026, 11, 10), calendar: utc))
        XCTAssertEqual(PhasePlan.projection([z], today: date(utc, 2026, 11, 10), currentKg: 80, calendar: utc).count, 1)
        XCTAssertFalse(PhasePlan.issues([z], calendar: utc).isEmpty)
        let ok = DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 4)
        let z2 = DietPhase(kind: .maintain, start: date(utc, 2026, 12, 8), weeks: 0)
        let pts = PhasePlan.projection([ok, z2], today: date(utc, 2026, 11, 10), currentKg: 80, calendar: utc)
        XCTAssertEqual(pts.first!.kg, 80)
        XCTAssertFalse(pts.isEmpty)
    }

    func test_adjacentPhasesHaveExactlyOneActivePhasePerDayAndNoIssue() {
        let a = DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 2)
        let b = DietPhase(kind: .maintain, start: date(utc, 2026, 11, 24), weeks: 2)
        XCTAssertEqual(PhasePlan.active([a, b], on: date(utc, 2026, 11, 23), calendar: utc)?.id, a.id)
        XCTAssertEqual(PhasePlan.active([a, b], on: date(utc, 2026, 11, 24), calendar: utc)?.id, b.id)
        XCTAssertTrue(PhasePlan.issues([a, b], calendar: utc).isEmpty)
        XCTAssertEqual(PhasePlan.upcomingBoundaries([a, b], after: date(utc, 2026, 11, 10), calendar: utc), [date(utc, 2026, 11, 24)])
    }

    // MARK: DST

    /// US fall-back is Sun 2026-11-01. A 1-week phase starting Oct 26 ends Nov 1 (inclusive); Nov 2 is outside.
    func test_phaseEndingOnTheFallBackDayIsActiveThroughThatDayOnly() {
        let ny = calendar("America/New_York")
        let p = DietPhase(kind: .cut, start: date(ny, 2026, 10, 26), weeks: 1)
        XCTAssertEqual(p.end(calendar: ny), date(ny, 2026, 11, 1))
        let lateOnTheLastDay = ny.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 23, minute: 30))!
        XCTAssertNotNil(PhasePlan.active([p], on: lateOnTheLastDay, calendar: ny))
        XCTAssertNil(PhasePlan.active([p], on: date(ny, 2026, 11, 2), calendar: ny))
        let pts = PhasePlan.projection([p], today: date(ny, 2026, 10, 26), currentKg: 80, calendar: ny)
        XCTAssertEqual(pts.count, 7)                                              // Oct 26 ... Nov 1 (last point = start of the last day)
        XCTAssertEqual(pts.map(\.day), (0...6).map { ny.date(byAdding: .day, value: $0, to: date(ny, 2026, 10, 26))! })
    }

    /// Spring-forward (Sun 2026-03-08): the 23-hour day must still count as one projected day.
    func test_projectionAcrossSpringForwardAdvancesOneDayPerPoint() {
        let ny = calendar("America/New_York")
        let p = DietPhase(kind: .cut, start: date(ny, 2026, 3, 2), weeks: 2, rateKgPerWeek: -0.7)
        let pts = PhasePlan.projection([p], today: date(ny, 2026, 3, 2), currentKg: 80, calendar: ny)
        XCTAssertEqual(pts.count, 14)
        XCTAssertEqual(pts.last!.kg, 80 - 13 * 0.1, accuracy: 1e-9)             // 13 daily steps of 0.1 kg
        for (x, y) in zip(pts, pts.dropFirst()) { XCTAssertEqual(ny.dateComponents([.day], from: x.day, to: y.day).day, 1) }
    }

    // MARK: outcome vs goal weight

    /// DietPhase.goalKg is documented as "the phase ends early (weight holds) once the projected weight reaches this", but
    /// PhasePlan.outcome ignores goalKg, so a phase whose weight is already at or past its goal still writes a deficit.
    func test_outcomeHoldsWeightWhenTheCutGoalIsAlreadyReached() {
        let p = DietPhase(kind: .cut, start: date(utc, 2026, 11, 10), weeks: 8, rateKgPerWeek: -0.5, goalKg: 80)
        let o = PhasePlan.outcome(for: p, expenditure: 2800, weightKg: 79, coachFloor: 1500)
        XCTAssertEqual(o.kcal, 2800, accuracy: 5, "weight 79 is past the 80 kg goal but the phase still writes \(Int(o.kcal)) kcal")
    }
}

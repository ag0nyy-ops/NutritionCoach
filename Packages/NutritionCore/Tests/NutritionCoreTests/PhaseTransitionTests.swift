import XCTest
@testable import NutritionCore

/// Audit findings F10 (nothing re-plans when the last phase ends) and F11 (editing any phase rewrote today's target).
final class PhaseTransitionTests: XCTestCase {
    private var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
    private let cut = DietPhase(kind: .cut, start: Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 10, day: 1))!, weeks: 4)

    func testNothingAppliedAndNoActivePhaseDoesNothing() {
        XCTAssertEqual(PhasePlan.transition([], lastApplied: nil, on: day(2026, 11, 10), calendar: cal), .none)
        XCTAssertEqual(PhasePlan.transition([cut], lastApplied: nil, on: day(2026, 12, 20), calendar: cal), .none)       // phase over, but never applied
    }

    func testANewActivePhaseStartsOnce() {
        XCTAssertEqual(PhasePlan.transition([cut], lastApplied: nil, on: day(2026, 10, 5), calendar: cal), .start(cut))
        XCTAssertEqual(PhasePlan.transition([cut], lastApplied: cut.id.uuidString, on: day(2026, 10, 6), calendar: cal), .none)
    }

    /// F10: the last phase has ended (or the active one was deleted): the goal's own plan resumes, once.
    func testWhenTheLastAppliedPhaseEndsThePlanResumes() {
        XCTAssertEqual(PhasePlan.transition([cut], lastApplied: cut.id.uuidString, on: day(2026, 11, 20), calendar: cal), .ended)
        XCTAssertEqual(PhasePlan.transition([], lastApplied: cut.id.uuidString, on: day(2026, 10, 5), calendar: cal), .ended)       // deleted
        XCTAssertEqual(PhasePlan.transition([cut], lastApplied: "", on: day(2026, 11, 20), calendar: cal), .none)                // already handled
    }

    /// F11: only a change that alters what the plan asks for (kind, rate, goal, start, length) on the phase in force re-plans today.
    func testEditingAPhaseOnlyReplansWhenItMattersToToday() {
        let today = day(2026, 10, 10)
        var renamedNothing = cut; renamedNothing.weeks = cut.weeks                                   // identical
        XCTAssertFalse(PhasePlan.editNeedsReplan(old: cut, new: renamedNothing, phases: [cut], today: today, calendar: cal))
        var faster = cut; faster.rateKgPerWeek = -0.6
        XCTAssertTrue(PhasePlan.editNeedsReplan(old: cut, new: faster, phases: [faster], today: today, calendar: cal))               // active phase, new rate
        var future = DietPhase(kind: .leanBulk, start: day(2026, 12, 1), weeks: 8)
        XCTAssertFalse(PhasePlan.editNeedsReplan(old: nil, new: future, phases: [cut, future], today: today, calendar: cal))          // a later phase being added
        future.rateKgPerWeek = 0.2
        XCTAssertFalse(PhasePlan.editNeedsReplan(old: future, new: future, phases: [cut, future], today: today, calendar: cal))
        let over = DietPhase(kind: .cut, start: day(2026, 8, 1), weeks: 4)                              // ended phase edited
        var overFaster = over; overFaster.rateKgPerWeek = -0.9
        XCTAssertFalse(PhasePlan.editNeedsReplan(old: over, new: overFaster, phases: [over, cut], today: today, calendar: cal))
    }
}

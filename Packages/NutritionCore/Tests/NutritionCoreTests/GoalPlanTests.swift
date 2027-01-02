import XCTest
@testable import NutritionCore

final class GoalPlanTests: XCTestCase {
    private let plan = GoalPlan.visibleAbs
    private let lb = 0.45359237

    func test_theWorkedExample() throws {
        guard case .cut(let t) = plan.evaluate(weightKg: 165 * lb, bodyFat: 18, sex: .male, age: 18) else { return XCTFail() }
        XCTAssertEqual(t.lossKg / lb, 11.25, accuracy: 0.1)
        XCTAssertEqual(t.weeksFast, 7)
        XCTAssertEqual(t.weeksSlow, 14)
        XCTAssertNotNil(t.sixtyDayRate)
        XCTAssertGreaterThan(t.ifGuessLowWeeks, t.weeksFast)
    }

    func test_sixtyDaysOnlyInsideOnePercent() {
        guard case .cut(let t) = plan.evaluate(weightKg: 165 * lb, bodyFat: 21, sex: .male, age: 20) else { return XCTFail() }
        XCTAssertNil(t.sixtyDayRate)
    }

    func test_noCutUnderEighteenOrAlreadyLean() {
        XCTAssertEqual(plan.evaluate(weightKg: 75, bodyFat: 20, sex: .male, age: 17.9), .underAge)
        XCTAssertEqual(plan.evaluate(weightKg: 75, bodyFat: 11, sex: .male, age: 30), .alreadyThere)
        XCTAssertEqual(plan.evaluate(weightKg: 60, bodyFat: 22, sex: .female, age: 30), .alreadyThere)
    }

    func test_longCutsGetABreakAndEveryPlanEndsMaintaining() {
        guard case .cut(let t) = plan.evaluate(weightKg: 100, bodyFat: 28, sex: .male, age: 30) else { return XCTFail() }
        let phases = plan.phases(timeline: t, weightKg: 100, rate: 0.005, start: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(phases.first?.kind, .cut)
        XCTAssertEqual(phases.first?.weeks, 12)
        XCTAssertEqual(phases[1].kind, .maintain)
        XCTAssertEqual(phases[1].weeks, 2)
        XCTAssertEqual(phases.last?.kind, .maintain)
        XCTAssertTrue(phases.allSatisfy { abs($0.rateKgPerWeek) <= 1.0 + 1e-9 })
        XCTAssertEqual(PhasePlan.issues(phases), [])
    }

    func test_proteinFollowsGoalWeight() {
        let m = plan.macros(MacroSettings(), weightKg: 80, goalKg: 72)
        XCTAssertEqual(m.proteinGrams, 158)
        XCTAssertEqual(MacroSplit.compute(kcal: 2200, weightKg: 74, settings: m).protein, 158)
        XCTAssertGreaterThanOrEqual(m.fatFloorPerKg * 80, 50)
    }
}

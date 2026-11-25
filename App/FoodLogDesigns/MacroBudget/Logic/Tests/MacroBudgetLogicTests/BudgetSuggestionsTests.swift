import XCTest
import NutritionCore
@testable import MacroBudgetLogic

final class MacroBudgetTests: XCTestCase {
    private let target = Nutrition(kcal: 2200, protein: 180, carbs: 220, fat: 70)

    func test_left_and_over() {
        let b = MacroBudget(target: target, eaten: Nutrition(kcal: 1500, protein: 90, carbs: 240, fat: 35))
        XCTAssertEqual(b.calories.left, 700)
        XCTAssertEqual(b.protein.left, 90)
        XCTAssertTrue(b.carbs.isOver)
        XCTAssertEqual(b.carbs.left, -20)
        XCTAssertEqual(b.remaining.carbs, 0)            // never negative in what foods are fitted into
        XCTAssertEqual(b.carbs.usedFraction, 1)
        XCTAssertEqual(b.carbs.overFraction, 20.0 / 220, accuracy: 1e-9)
    }

    func test_noTarget() {
        let b = MacroBudget(target: nil, eaten: Nutrition(kcal: 400, protein: 30, carbs: 40, fat: 10))
        XCTAssertFalse(b.hasTarget)
        XCTAssertEqual(b.calories.usedFraction, 0)
        XCTAssertFalse(b.calories.isOver)
    }

    func test_after() {
        let b = MacroBudget(target: target, eaten: Nutrition()).after(Nutrition(kcal: 200, protein: 25, carbs: 10, fat: 5))
        XCTAssertEqual(b.calories.left, 2000)
        XCTAssertEqual(b.protein.left, 155)
    }
}

final class BudgetSuggestionsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func food(_ name: String, _ n: Nutrition, uses: Int = 3, daysAgo: Double = 1) -> BudgetCandidate {
        BudgetCandidate(id: UUID(), name: name, portion: n, useCount: uses, lastUsed: now.addingTimeInterval(-daysAgo * 86_400))
    }
    private let chicken = Nutrition(kcal: 180, protein: 35, carbs: 0, fat: 4)
    private let pizza = Nutrition(kcal: 850, protein: 30, carbs: 90, fat: 38)
    private let rice = Nutrition(kcal: 240, protein: 4, carbs: 53, fat: 1)

    func test_dropsFoodsThatBlowTheBudget() {
        let b = MacroBudget(target: Nutrition(kcal: 2200, protein: 180, carbs: 220, fat: 70),
                            eaten: Nutrition(kcal: 1700, protein: 120, carbs: 150, fat: 50))   // 500 kcal, 60 P, 70 C, 20 F left
        let s = BudgetSuggestions.rank([food("Pizza", pizza), food("Chicken", chicken), food("Rice", rice)], budget: b, now: now)
        XCTAssertEqual(Set(s.map(\.candidate.name)), ["Chicken", "Rice"])
    }

    func test_proteinGap_putsLeanProteinFirst() {
        let b = MacroBudget(target: Nutrition(kcal: 2200, protein: 180, carbs: 220, fat: 70),
                            eaten: Nutrition(kcal: 1200, protein: 60, carbs: 120, fat: 30))
        let s = BudgetSuggestions.rank([food("Rice", rice, uses: 3), food("Chicken", chicken, uses: 3)], budget: b, now: now)
        XCTAssertEqual(s.first?.candidate.name, "Chicken")
        XCTAssertEqual(s.first?.why, .protein)
        XCTAssertEqual(s.first?.after.kcal, 1000 - 180)
    }

    func test_neverLogged_andZeroCalorie_areSkipped() {
        let b = MacroBudget(target: Nutrition(kcal: 2000, protein: 150, carbs: 200, fat: 60), eaten: Nutrition())
        let s = BudgetSuggestions.rank([food("New", chicken, uses: 0), food("Water", Nutrition())], budget: b, now: now)
        XCTAssertTrue(s.isEmpty)
    }

    func test_sameNameShowsOnce_andLimit() {
        let b = MacroBudget(target: Nutrition(kcal: 3000, protein: 200, carbs: 300, fat: 100), eaten: Nutrition())
        var foods = [food("Chicken", chicken), food("chicken", chicken)]
        foods += (0..<10).map { food("Food \($0)", rice) }
        let s = BudgetSuggestions.rank(foods, budget: b, now: now, limit: 6)
        XCTAssertEqual(s.count, 6)
        XCTAssertEqual(s.filter { $0.candidate.name.lowercased() == "chicken" }.count, 1)
    }

    func test_noTarget_stillSuggestsYourFoods() {
        let b = MacroBudget(target: nil, eaten: Nutrition())
        let s = BudgetSuggestions.rank([food("Pizza", pizza, uses: 9), food("Rice", rice, uses: 1, daysAgo: 20)], budget: b, now: now)
        XCTAssertEqual(s.map(\.candidate.name), ["Pizza", "Rice"])
    }
}

import XCTest
@testable import NutritionCore

final class MacroRingOrderTests: XCTestCase {
    func test_cuttingTarget_proteinLeadsThenCarbsThenFat() {
        // 2,000 kcal cut: 180 g protein (720), 150 g carbs (600), 60 g fat (540)
        XCTAssertEqual(MacroRingOrder.order(protein: 180, carbs: 150, fat: 60), [.protein, .carbs, .fat])
    }
    func test_maintenanceTarget_carbsFatProtein() {
        // 2,500 kcal: protein 150 g (600), carbs 300 g (1,200), fat 80 g (720)
        XCTAssertEqual(MacroRingOrder.order(protein: 150, carbs: 300, fat: 80), [.carbs, .fat, .protein])
    }
    func test_bulkingTarget_carbsFatProtein() {
        // 3,200 kcal: protein 160 g (640), carbs 450 g (1,800), fat 90 g (810)
        XCTAssertEqual(MacroRingOrder.order(protein: 160, carbs: 450, fat: 90), [.carbs, .fat, .protein])
    }
    func test_highFatTarget_fatOutermost() {
        // 2,300 kcal high fat: protein 130 g (520), carbs 40 g (160), fat 180 g (1,620)
        XCTAssertEqual(MacroRingOrder.order(protein: 130, carbs: 40, fat: 180), [.fat, .protein, .carbs])
    }
    func test_gramsAreNotTheMeasure_fatIsNineCaloriesPerGram() {
        // 90 g protein is 360 kcal, 50 g fat is 450 kcal: fat outranks protein although it has fewer grams
        XCTAssertEqual(MacroRingOrder.order(protein: 90, carbs: 0, fat: 50).first, .fat)
    }
    func test_ties_breakCarbsThenProteinThenFat() {
        // 100 g protein, 100 g carbs and 44.44 g fat are each 400 kcal
        XCTAssertEqual(MacroRingOrder.order(protein: 100, carbs: 100, fat: 400.0 / 9), [.carbs, .protein, .fat])
        XCTAssertEqual(MacroRingOrder.order(protein: 0, carbs: 0, fat: 0), [.carbs, .protein, .fat])          // no target yet
        XCTAssertEqual(MacroRingOrder.order(protein: 100, carbs: 50, fat: 22.2), [.protein, .carbs, .fat])    // 400, 200, 199.8: a clear order is not a tie
    }
    func test_orderIsRecomputedWheneverTheTargetChanges() {
        let maintenance = MacroRingOrder.order(protein: 150, carbs: 300, fat: 80)
        let afterSwitchToKeto = MacroRingOrder.order(protein: 130, carbs: 40, fat: 180)
        XCTAssertNotEqual(maintenance, afterSwitchToKeto)
        XCTAssertEqual(MacroRingOrder.order(protein: 150, carbs: 300, fat: 80), maintenance)                  // pure: same targets, same order
    }
}

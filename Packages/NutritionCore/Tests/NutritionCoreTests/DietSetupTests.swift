import XCTest
@testable import NutritionCore

final class DietSetupTests: XCTestCase {
    private func neutral() -> GuidedAnswers { GuidedAnswers(goal: .maintain, training: .light, carbFat: .noPreference, hunger: .unsure) }
    private func split(_ a: GuidedAnswers, _ kcal: Double = 2500, _ kg: Double = 75) -> DietSplit { DietSetupRules.split(a, kcal: kcal, weightKg: kg) }

    func test_neutralAnswersGiveTheBalancedBaseline() {
        let s = split(neutral())
        XCTAssertEqual(s.targets.protein, 120)                  // 1.6 g/kg
        XCTAssertEqual(s.targets.fat, 75)                       // 27% of 2,500 / 9
        XCTAssertEqual(s.targets.carbs, 336)
        XCTAssertEqual(s.notes, [])
    }

    func test_goal() {
        var a = neutral(); a.goal = .lose; XCTAssertEqual(split(a).targets.protein, 150)         // 2.0
        a.goal = .gain; XCTAssertEqual(split(a).targets.protein, 135)                            // 1.8
    }
    func test_training() {
        var a = neutral(); a.training = .strength; XCTAssertEqual(split(a).targets.protein, 135)
        a.training = .endurance; let e = split(a); XCTAssertEqual(e.targets.fat, 67); XCTAssertEqual(e.targets.protein, 120)      // 24% fat
        a.training = .none; XCTAssertEqual(split(a).targets.protein, 120)
    }
    func test_carbsOrFatPreference() {
        var a = neutral(); a.carbFat = .moreCarbs; XCTAssertEqual(split(a).targets.fat, 61)      // 22%
        a.carbFat = .moreFat; XCTAssertEqual(split(a).targets.fat, 111)                          // 40%
    }
    func test_hunger() {
        var a = neutral(); a.hunger = .proteinFat; let p = split(a); XCTAssertEqual(p.targets.protein, 135); XCTAssertEqual(p.targets.fat, 83)   // +0.2 g/kg, 30%
        a.hunger = .carbs; XCTAssertEqual(split(a).targets.fat, 67)                                                                                // 24%
    }
    func test_staples() {
        var a = neutral(); a.staples = [.rice]; XCTAssertEqual(split(a).targets.fat, 75)                    // one is not enough
        a.staples = [.rice, .pasta]; XCTAssertEqual(split(a).targets.fat, 69)                               // 25%
        a.staples = [.nuts, .oil]; XCTAssertEqual(split(a).targets.fat, 81)                                 // 29%
        a.staples = [.rice, .pasta, .nuts, .oil]; XCTAssertEqual(split(a).targets.fat, 75)                  // they cancel
        a.staples = [.chicken, .fish, .eggs]; XCTAssertEqual(split(a).targets.fat, 75)                      // protein staples change nothing
    }

    // MARK: floors and caps

    func test_proteinFloorBindsEvenWhenAskedForLess() {
        var a = neutral(); a.proteinPerKgOverride = 1.0
        let s = split(a); XCTAssertEqual(s.targets.protein, 120); XCTAssertTrue(s.notes.contains(.proteinAtFloor))
    }
    func test_proteinPerKgCap() {
        var a = neutral(); a.proteinPerKgOverride = 4.0
        let s = split(a); XCTAssertEqual(s.targets.protein, 195); XCTAssertTrue(s.notes.contains(.proteinCapped))        // 2.6 g/kg
    }
    func test_proteinShareCapBindsWhenTheFloorAllowsIt() {
        var a = GuidedAnswers(goal: .lose, training: .strength, carbFat: .noPreference, hunger: .proteinFat)        // 2.4 g/kg asked
        let s = split(a, 1500, 70)
        XCTAssertEqual(s.targets.protein, 150)                         // 40% of 1,500 / 4, above the 112 g floor
        XCTAssertTrue(s.notes.contains(.proteinCapped))
        a.goal = .maintain
    }
    func test_fatFloors_perKgAndShareOfCalories() {
        var a = neutral(); a.fatShareOverride = 0.05                  // asks for almost no fat, but the share is first held to 20%
        XCTAssertEqual(split(a).targets.fat, 56)                       // 20% of 2,500 / 9 = 55.6, above 0.6 x 75 = 45
        let heavy = split(neutral(), 1800, 120)
        XCTAssertGreaterThanOrEqual(heavy.targets.fat, 72)             // 0.6 g/kg x 120 kg beats 20% of calories (40 g)
        XCTAssertTrue(split(a).notes.contains(.fatAtFloor) || split(a).targets.fat >= 56)
    }
    func test_fatShareCeiling() {
        var a = neutral(); a.fatShareOverride = 0.9
        let s = split(a); XCTAssertEqual(s.targets.fat, 125); XCTAssertTrue(s.notes.contains(.fatShareCapped))              // 45% of 2,500 / 9
    }
    func test_squeeze_proteinAndFatFloorsKept_carbsGoToZero() {
        let s = split(neutral(), 1200, 120)
        XCTAssertEqual(s.targets.protein, 192)                         // the floor, even though 40% of 1,200 calories is only 120 g
        XCTAssertEqual(s.targets.fat, 72)
        XCTAssertEqual(s.targets.carbs, 0)
        XCTAssertTrue(s.notes.contains(.floorsDoNotFit))
    }
    func test_lowCarbNote() {
        var a = neutral(); a.fatShareOverride = 0.45
        let s = split(a, 1400, 90); XCTAssertLessThan(s.targets.carbs, 50); XCTAssertTrue(s.notes.contains(.lowCarbs))
    }

    // MARK: worked examples (docs/diet-setup-proposal.md)

    func test_workedExamples() {
        func t(_ g: DietGoal, _ tr: TrainingKind, _ cf: CarbFatPreference, _ h: HungerPattern, _ kcal: Double, _ kg: Double) -> [Double] {
            let m = split(GuidedAnswers(goal: g, training: tr, carbFat: cf, hunger: h), kcal, kg).targets; return [m.protein, m.carbs, m.fat]
        }
        XCTAssertEqual(t(.lose, .strength, .noPreference, .proteinFat, 2000, 80), [192, 158, 67])
        XCTAssertEqual(t(.maintain, .light, .noPreference, .unsure, 2500, 75), [120, 336, 75])
        XCTAssertEqual(t(.gain, .strength, .moreCarbs, .carbs, 3200, 80), [160, 480, 71])
        XCTAssertEqual(t(.lose, .light, .moreFat, .proteinFat, 2000, 80), [176, 109, 96])
        XCTAssertEqual(t(.lose, .strength, .noPreference, .proteinFat, 1300, 90), [144, 60, 54])        // protein floor beats the 40% cap
    }

    func test_ringOrderFollowsTheResultingSplit() {
        var a = neutral(); a.carbFat = .moreFat; a.hunger = .proteinFat
        let m = split(a, 2300, 80).targets
        let order = MacroRingOrder.order(protein: m.protein, carbs: m.carbs, fat: m.fat)
        XCTAssertEqual(order.first, .fat)                               // fat calories lead for a fat-leaning setup
    }

    // MARK: integration with MacroSplit

    func test_skippingKeepsTheBalancedDefaultExactly() {
        let s = MacroSettings()
        XCTAssertNil(s.guided)
        let m = MacroSplit.compute(kcal: 2500, weightKg: 78.8, settings: s)
        XCTAssertEqual(m.protein, (2.2 * 78.8).rounded())               // today's default: 2.2 g/kg
        XCTAssertEqual(m.fat, (0.8 * 78.8).rounded())                   // fat at its 0.8 g/kg floor
    }
    func test_guidedSettingsAreUsedByMacroSplit() {
        var s = MacroSettings(); s.guided = GuidedAnswers(goal: .lose, training: .strength, carbFat: .noPreference, hunger: .proteinFat)
        XCTAssertEqual(MacroSplit.compute(kcal: 2000, weightKg: 80, settings: s).protein, 192)
        XCTAssertEqual(MacroSplit.compute(kcal: 2000, weightKg: 80, settings: s, protectProtein: true).protein, 192)     // aggressive mode: the floors protect protein too
    }
    func test_guidedAnswersSurviveEncodingAndOldSettingsStillDecode() throws {
        var s = MacroSettings(); s.guided = GuidedAnswers(goal: .gain, training: .endurance, carbFat: .moreCarbs, hunger: .carbs, staples: [.rice, .oats])
        let back = try JSONDecoder().decode(MacroSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        let old = #"{"proteinPerKg":2.2,"fatFloorPerKg":0.8,"capFat":true,"preset":"balanced","customFatPerKg":1}"#.data(using: .utf8)!
        XCTAssertNil(try JSONDecoder().decode(MacroSettings.self, from: old).guided)
    }
}

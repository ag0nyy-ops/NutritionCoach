import XCTest
@testable import NutritionCore

private let us = ["Nutrition Facts", "8 servings per container", "Serving size 2/3 cup (55g)", "Amount per serving", "Calories 230", "Total Fat 8g 10%",
                  "Saturated Fat 1g 5%", "Sodium 160mg 7%", "Total Carbohydrate 37g 13%", "Dietary Fiber 4g 14%", "Total Sugars 12g", "Protein 3g"]
private let eu = ["Nutrition information", "Typical values per 100 g per serving (30 g)", "Energy 1046 kJ / 250 kcal 314 kJ / 75 kcal", "Fat 8.5 g 2.6 g",
                  "Carbohydrate 36 g 10.8 g", "Protein 7.5 g 2.3 g", "Salt 0.9 g 0.3 g"]

final class LabelBasisTests: XCTestCase {
    func test_usPanelIsPerServing() {
        let l = LabelParser.parse(lines: us)
        XCTAssertEqual(l.basis, .perServing)
        XCTAssertEqual(l.kcal, 230); XCTAssertEqual(l.protein, 3); XCTAssertEqual(l.carbs, 37); XCTAssertEqual(l.fat, 8)
        XCTAssertEqual(l.servingGrams, 55)
    }
    func test_euPanelIsPer100gAndKcalNotKj() {
        let l = LabelParser.parse(lines: eu)
        XCTAssertEqual(l.basis, .per100g)
        XCTAssertEqual(l.kcal, 250)                  // not the 1046 kJ
        XCTAssertEqual(l.fat, 8.5); XCTAssertEqual(l.carbs, 36); XCTAssertEqual(l.protein, 7.5)
    }
    func test_per100gOnlyHeader() {
        let l = LabelParser.parse(lines: ["Nutrition Facts per 100 g", "Calories 120", "Fat 3 g", "Carbohydrate 15 g", "Protein 8 g"])
        XCTAssertEqual(l.basis, .per100g)
    }
}

final class NutritionPanelTests: XCTestCase {
    func test_panelsScoreHighAndRandomTextDoesNot() {
        XCTAssertGreaterThanOrEqual(NutritionPanel.score(lines: us), 5)
        XCTAssertGreaterThanOrEqual(NutritionPanel.score(lines: eu), 4)
        XCTAssertLessThan(NutritionPanel.score(lines: ["Best before 12/2027", "Keep refrigerated", "Product of Canada"]), 2)
        XCTAssertTrue(NutritionPanel.isPanel(lines: us))
        XCTAssertFalse(NutritionPanel.isPanel(lines: ["Total fat", "Keep cool"]))
    }
}

final class LabelStabilizerTests: XCTestCase {
    private func frame(kcal: Double? = 230, p: Double? = 3, c: Double? = 37, f: Double? = 8, serving: Double? = 55) -> ParsedLabel {
        var l = ParsedLabel(); l.kcal = kcal; l.protein = p; l.carbs = c; l.fat = f; l.servingGrams = serving; return l
    }

    func test_acceptsOnlyAfterEnoughAgreeingFrames() {
        var s = LabelStabilizer()
        for _ in 0..<3 { if case .stable = s.add(frame()) { XCTFail("accepted too early") } }
        var accepted: ParsedLabel?
        for _ in 0..<3 { if case .stable(let l, _) = s.add(frame()) { accepted = l } }
        XCTAssertEqual(accepted?.kcal, 230); XCTAssertEqual(accepted?.fat, 8); XCTAssertEqual(accepted?.servingGrams, 55)
    }

    func test_oneMisreadFrameDoesNotChangeTheAnswer() {
        var s = LabelStabilizer(), accepted: ParsedLabel?
        for i in 0..<8 {
            let r = s.add(i == 2 ? frame(kcal: 280) : (i == 4 ? frame(f: 6) : frame()))       // 28O misread, 6 for 8
            if case .stable(let l, _) = r { accepted = l }
        }
        XCTAssertEqual(accepted?.kcal, 230); XCTAssertEqual(accepted?.fat, 8)
    }

    func test_disagreeingFramesNeverSettle() {
        var s = LabelStabilizer()
        for i in 0..<20 {
            if case .stable = s.add(frame(kcal: 200 + Double(i % 4) * 10)) { XCTFail("accepted a flickering calorie value") }
        }
    }

    func test_valuesCanArriveAcrossFrames() {
        var s = LabelStabilizer(), accepted: ParsedLabel?
        for i in 0..<12 {          // calories and fat in view early, protein and carbs later
            let r = s.add(frame(p: i >= 4 ? 3 : nil, c: i >= 4 ? 37 : nil))
            if case .stable(let l, _) = r { accepted = l }
        }
        XCTAssertEqual(accepted?.protein, 3); XCTAssertEqual(accepted?.carbs, 37)
    }

    func test_flagsMacrosThatDoNotMatchCalories() {
        var s = LabelStabilizer(), mismatch: Bool?
        for _ in 0..<8 { if case .stable(_, let m) = s.add(frame(kcal: 900, p: 3, c: 37, f: 8)) { mismatch = m } }     // macros add up to about 230
        XCTAssertEqual(mismatch, true)
        var ok = LabelStabilizer(), fine: Bool?
        for _ in 0..<8 { if case .stable(_, let m) = ok.add(frame()) { fine = m } }
        XCTAssertEqual(fine, false)
    }

    func test_progressRisesAsFramesAgree() {
        var s = LabelStabilizer(); var last = 0.0
        for _ in 0..<4 { _ = s.add(frame()); XCTAssertGreaterThanOrEqual(s.progress, last); last = s.progress }
        XCTAssertGreaterThan(s.progress, 0.5)
    }

    func test_resetClearsEverything() {
        var s = LabelStabilizer()
        for _ in 0..<5 { _ = s.add(frame()) }
        s.reset()
        XCTAssertEqual(s.progress, 0)
    }
}

final class ScanCoachTests: XCTestCase {
    private func sig(_ t: Double, items: Int = 0, panel: Int = 0, cover: Double = 0, motion: Double = 0, focus: Bool = false, near: Bool = false,
                     smudge: ScanSignals.Smudge = .unsupported, progressed: Bool = false) -> ScanSignals {
        ScanSignals(time: t, itemCount: items, panelScore: panel, coverage: cover, motion: motion, adjustingFocus: focus, lensNearLimit: near, smudge: smudge, progressed: progressed)
    }
    private func run(_ coach: inout ScanCoach, from: Double, to: Double, _ make: (Double) -> ScanSignals) {
        var t = from; while t <= to { coach.update(make(t)); t += 0.3 }
    }

    func test_nothingShownBeforeFiveSecondsOfNoProgress() {
        var c = ScanCoach(); c.reset(at: 0)
        run(&c, from: 0, to: 4.8) { sig($0, items: 0) }
        XCTAssertNil(c.hint)
    }

    func test_smudgeSignalWinsAndShowsAfterStall() {
        var c = ScanCoach(); c.reset(at: 0)
        run(&c, from: 0, to: 8) { sig($0, items: 6, panel: 3, smudge: .smudged) }
        XCTAssertEqual(c.hint, .wipeLens)
    }

    func test_noTextAtAllWithoutASignalSuggestsWipingTheLens() {
        var c = ScanCoach(); c.reset(at: 0)
        run(&c, from: 0, to: 8) { sig($0, items: 0) }
        XCTAssertEqual(c.hint, .wipeLens)
    }

    func test_tooCloseSuggestsMovingBack() {
        var c = ScanCoach(); c.reset(at: 0)
        run(&c, from: 0, to: 9) { sig($0, items: 12, panel: 3, cover: 0.9, focus: true, near: true) }
        XCTAssertEqual(c.hint, .moveBack)
    }

    func test_shakyFramesDoNotMakeTheHintFlash() {
        var c = ScanCoach(); c.reset(at: 0)
        var shown: [Bool] = []
        // the camera shakes on and off every 0.6 s for 14 s with no progress
        run(&c, from: 0, to: 14) { t in sig(t, items: 8, panel: 3, cover: 0.4, motion: Int(t / 0.6) % 2 == 0 ? 0.5 : 0.01) ; }
        var t = 14.0; var last: ScanHint? = c.hint; var changes = 0
        while t < 30 { c.update(sig(t, items: 8, panel: 3, cover: 0.4, motion: Int(t / 0.6) % 2 == 0 ? 0.5 : 0.01)); shown.append(c.hint != nil); if c.hint != last { changes += 1; last = c.hint }; t += 0.3 }
        XCTAssertLessThanOrEqual(changes, 2)           // at most appears / settles; never blinks
    }

    func test_progressHidesTheHintAndRestartsTheClock() {
        var c = ScanCoach(); c.reset(at: 0)
        run(&c, from: 0, to: 8) { sig($0, items: 0) }
        XCTAssertNotNil(c.hint)
        c.update(sig(8.3, items: 10, panel: 4, progressed: true))
        XCTAssertNil(c.hint)
        run(&c, from: 8.6, to: 12) { sig($0, items: 0) }
        XCTAssertNil(c.hint)                              // a fresh 5 s must pass first
    }

    func test_dismissedHintStaysAwayForAWhile() {
        var c = ScanCoach(); c.reset(at: 0)
        run(&c, from: 0, to: 8) { sig($0, items: 0) }
        XCTAssertNotNil(c.hint)
        c.dismiss(at: 8)
        run(&c, from: 8.3, to: 25) { sig($0, items: 0) }
        XCTAssertNil(c.hint)
        run(&c, from: 25.3, to: 40) { sig($0, items: 0) }
        XCTAssertNotNil(c.hint)
    }
}

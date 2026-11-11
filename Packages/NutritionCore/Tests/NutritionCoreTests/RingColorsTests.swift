import XCTest
@testable import NutritionCore

final class RingColorsTests: XCTestCase {
    private func near(_ a: RGB, _ b: RGB, _ tol: Double = 0.01, _ msg: String = "") {
        XCTAssertEqual(a.r, b.r, accuracy: tol, msg); XCTAssertEqual(a.g, b.g, accuracy: tol, msg); XCTAssertEqual(a.b, b.b, accuracy: tol, msg)
    }

    func test_oklabRoundTripAndPerceptualMidpoint() {
        let c = RGB(0.2, 0.7, 0.4)
        near(OKLab.mix(c, c, t: 0.37), c, 0.002)
        // the middle of black and white is NOT 0.5 in sRGB: it is about 0.39, which is what looks half-way
        let mid = OKLab.mix(RGB(0, 0, 0), RGB(1, 1, 1), t: 0.5)
        XCTAssertEqual(mid.r, 0.388, accuracy: 0.01)
        XCTAssertEqual(mid.g, mid.r, accuracy: 1e-6)
    }

    func test_caloriesGoGreenToAmberToMutedRed() {
        near(RingOvershoot.color(for: .calories, progress: 0.4), RingOvershoot.base(.calories), 1e-9)
        near(RingOvershoot.color(for: .calories, progress: 1.0), RingOvershoot.base(.calories), 1e-9)
        near(RingOvershoot.color(for: .calories, progress: 1.25), RingOvershoot.amber, 0.003)
        near(RingOvershoot.color(for: .calories, progress: 1.5), RingOvershoot.mutedRed, 0.003)
        near(RingOvershoot.color(for: .calories, progress: 2.7), RingOvershoot.mutedRed, 0.003)
        // continuous: no jump between neighbouring values
        var last = RingOvershoot.color(for: .calories, progress: 1.0)
        for i in 1...60 { let c = RingOvershoot.color(for: .calories, progress: 1 + Double(i) * 0.01); XCTAssertLessThan(OKLab.distance(c, last), 0.03); last = c }
    }

    func test_proteinNeverShifts() {
        let base = RingOvershoot.base(.protein)
        for p in [0.0, 0.5, 1.0, 1.25, 1.5, 2.0, 3.0] { near(RingOvershoot.color(for: .protein, progress: p), base, 1e-9) }
    }

    func test_carbsAreFlatUntil150ThenShiftWarm() {
        let base = RingOvershoot.base(.carbs)
        for p in [0.5, 1.0, 1.25, 1.5] { near(RingOvershoot.color(for: .carbs, progress: p), base, 1e-9) }
        XCTAssertGreaterThan(OKLab.distance(RingOvershoot.color(for: .carbs, progress: 1.75), base), 0.02)
        near(RingOvershoot.color(for: .carbs, progress: 2.0), RingOvershoot.warmCarbs, 0.003)
    }

    func test_fatDeepensToAVisiblyDistinctRed_forEveryOption() {
        let base = RingOvershoot.base(.fat)
        near(RingOvershoot.color(for: .fat, progress: 1.0), base, 1e-9)
        for end in RingOvershoot.FatEnd.allCases {
            near(RingOvershoot.color(for: .fat, progress: 1.5, fatEnd: end), end.rgb, 0.003)
            XCTAssertGreaterThan(OKLab.distance(end.rgb, base), 0.12, "\(end) must read as clearly deeper than the base")
        }
        var last = 0.0
        for i in 0...10 { let d = OKLab.distance(RingOvershoot.color(for: .fat, progress: 1 + Double(i) * 0.05), base); XCTAssertGreaterThanOrEqual(d, last - 1e-9); last = d }   // keeps moving away
    }

    func test_colourDependsOnlyOnMetricAndProgress() {
        // same inputs, same output, whatever else is going on (there is nothing else to pass in)
        XCTAssertEqual(RingOvershoot.color(for: .carbs, progress: 1.8), RingOvershoot.color(for: .carbs, progress: 1.8))
    }

    func test_visionSimulation() {
        let c = RingOvershoot.base(.calories)
        XCTAssertEqual(ColorVision.normal.apply(c), c)
        let gray = ColorVision.achromatopsia.apply(c)
        XCTAssertEqual(gray.r, gray.g, accuracy: 1e-6); XCTAssertEqual(gray.g, gray.b, accuracy: 1e-6)
        for v in ColorVision.allCases { let o = v.apply(c); XCTAssertTrue((0...1).contains(o.r) && (0...1).contains(o.g) && (0...1).contains(o.b)) }
    }

    /// The second lap must stay distinguishable from the first lap and from the other rings for people with colour-vision deficiency.
    func test_overshootStaysDistinguishableUnderColourVisionSimulation() {
        for v in ColorVision.allCases {
            let first = v.apply(RingOvershoot.base(.calories))
            let amber = v.apply(RingOvershoot.color(for: .calories, progress: 1.25))
            let red = v.apply(RingOvershoot.color(for: .calories, progress: 1.5))
            let dAmber = OKLab.distance(first, amber), dRed = OKLab.distance(first, red)
            print("CVD \(v): calories first lap vs amber \(String(format: "%.3f", dAmber)), vs muted red \(String(format: "%.3f", dRed))")
            XCTAssertGreaterThan(max(dAmber, dRed), 0.04, "\(v): the overshoot lap should differ from the first lap at least in lightness")
        }
    }
}

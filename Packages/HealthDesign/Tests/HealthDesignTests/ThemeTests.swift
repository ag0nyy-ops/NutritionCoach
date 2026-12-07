import XCTest
@testable import HealthDesign

final class ThemeTests: XCTestCase {
    func test_contrastMath() {
        XCTAssertEqual(ThemeRGB.white.contrast(with: ThemeRGB(0, 0, 0)), 21, accuracy: 0.01)
        XCTAssertEqual(ThemeRGB.white.contrast(with: .white), 1, accuracy: 1e-9)
    }

    /// Every metric colour reads as text and graphics: light value on white, dark value on the dark card, both at least 3:1.
    func test_metricColoursHoldContrastInBothModes() {
        for (name, pair) in Theme.Swatch.all {
            XCTAssertGreaterThanOrEqual(pair.light.contrast(with: .white), 3.0, "\(name) light on white")
            XCTAssertGreaterThanOrEqual(pair.dark.contrast(with: .darkCard), 3.0, "\(name) dark on the dark card")
        }
    }

    /// Increase Contrast makes every metric colour stand out more against its background than the standard value does.
    func test_increaseContrastRaisesContrast() {
        for (name, pair) in Theme.Swatch.all {
            XCTAssertGreaterThan(pair.resolved(dark: false, highContrast: true).contrast(with: .white), pair.light.contrast(with: .white), "\(name) light")
            XCTAssertGreaterThan(pair.resolved(dark: true, highContrast: true).contrast(with: .darkCard), pair.dark.contrast(with: .darkCard), "\(name) dark")
            XCTAssertEqual(pair.resolved(dark: false), pair.light)
            XCTAssertEqual(pair.resolved(dark: true), pair.dark)
        }
    }

    /// Accents are used as tints in both modes and under white labels.
    func test_accentsWorkAsTintAndUnderWhiteLabels() {
        for a in HealthAccent.all {
            XCTAssertGreaterThanOrEqual(a.fill.contrast(with: .white), 3.0, "\(a.name) under a white label")
            XCTAssertGreaterThanOrEqual(a.fill.contrast(with: .darkCard), 3.0, "\(a.name) on the dark card")
        }
        XCTAssertEqual(Set(HealthAccent.all.map(\.fill)).count, HealthAccent.all.count, "each app has its own accent")
    }

    func test_spacingIsAFourPointScale() {
        let scale = [Theme.Spacing.xxs, Theme.Spacing.xs, Theme.Spacing.sm, Theme.Spacing.md, Theme.Spacing.lg, Theme.Spacing.xl, Theme.Spacing.xxl]
        XCTAssertEqual(scale, scale.sorted())
        for s in scale { XCTAssertEqual(s.truncatingRemainder(dividingBy: 4), 0, "\(s) is on the 4-point grid") }
        XCTAssertGreaterThanOrEqual(Theme.Spacing.rowMinHeight, 44)
    }

    func test_radiiGetSmallerInward() {
        XCTAssertGreaterThan(Theme.Radius.card, Theme.Radius.tile)
        XCTAssertGreaterThan(Theme.Radius.tile, Theme.Radius.control)
        XCTAssertGreaterThan(Theme.Radius.control, Theme.Radius.chip)
    }

    func test_recoveryStatesRunRedToGreen() {
        XCTAssertEqual(RecoveryState.allCases, [.low, .strained, .moderate, .ready])
        XCTAssertEqual(Theme.Swatch.recovery(.ready), Theme.Swatch.recoveryReady)
        XCTAssertEqual(Theme.Swatch.recovery(.low), Theme.Swatch.recoveryLow)
        for s in RecoveryState.allCases { XCTAssertFalse(s.title.isEmpty) }
    }
}

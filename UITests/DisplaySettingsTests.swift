import XCTest

/// The main screens under the iPhone settings that change how the app looks: every text size from xSmall to the largest accessibility size,
/// Bold Text, Display Zoom (a narrower screen) and dark mode. Simulator only, seeded data, the Summary rings showing made-up totals.
///
/// Every screen is kept as a screenshot attachment named `<screen> <setting>` so a person can flip through them in the test report, and the
/// accessibility audit's clipping and Dynamic Type findings are printed as `DISPLAY <screen> <setting>: ...`. Text that is cut off
/// ("textClipped") fails the test. Increase Contrast, Reduce Transparency and Reduce Motion are switched on the simulator itself by
/// `tools/display-matrix.sh`, which runs this class once per setting.
final class DisplaySettingsTests: AppTestCase {
    private let seeds = ["-seedDemoWeights", "YES", "-seedDemoFood", "YES", "-seedDemoExpenditure", "YES"]
    private let screens: [(name: String, args: [String])] = [
        ("summary", ["-ringsDemo", "YES"]),
        ("food", ["-startTab", "food"]),
        ("add-food", ["-startTab", "food", "-openAddFood", "YES"]),
        ("food-detail", ["-startTab", "food", "-openAddFood", "YES", "-openSheet", "detail"]),
        ("plan", ["-startTab", "plan"]),
        ("settings", ["-openSettings", "YES"]),
    ]

    private final class Collector: @unchecked Sendable {
        var failures: [String] = []
        var notes: [String] = []
    }

    /// Opens every screen with `extra` launch arguments at `size` (a UIContentSizeCategory suffix: XS, L, XXXL, AccessibilityXXXL...).
    private func sweep(_ setting: String, size: String, extra: [String] = []) throws {
        let found = Collector()
        for (i, screen) in screens.enumerated() {
            // the plan seed isn't idempotent, so only the first launch of a sweep adds it; the others are
            launch(seeds + (i == 0 ? ["-seedDemoStrategy", "YES"] : []) + screen.args + extra, large: size, tabBar: false)
            sleep(3)
            shot("\(screen.name) \(setting)")
            let label = "\(screen.name) \(setting)"
            try app.performAccessibilityAudit(for: [.textClipped, .dynamicType, .contrast]) { issue in
                let line = "DISPLAY \(label): \(issue.auditType.rawValue) | \(issue.compactDescription) | \(issue.element?.label ?? "-")"
                // Clipped text is ours to fix; the simulator also reports text that is only scrolled partly off screen or sits under the
                // toolbar glass, so a clip with no element, or on a stock system control, is noted rather than failed.
                let ours = issue.auditType == .textClipped && !(issue.element?.label.isEmpty ?? true) && issue.element?.elementType != .navigationBar
                    && issue.element?.elementType != .tabBar
                if ours { found.failures.append(line) } else { found.notes.append(line) }
                return true
            }
        }
        for n in found.notes { print("NOTE " + n) }
        XCTAssertTrue(found.failures.isEmpty, "\(found.failures.count) clipped texts:\n" + found.failures.joined(separator: "\n"))
    }

    // Text size, smallest to largest (Settings > Display & Brightness > Text Size, then Accessibility > Larger Text)
    func testTextSizeXSmall() throws { try sweep("xSmall", size: "XS") }
    func testTextSizeDefault() throws { try sweep("default", size: "L") }
    func testTextSizeXLarge() throws { try sweep("xLarge", size: "XL") }
    func testTextSizeXXLarge() throws { try sweep("xxLarge", size: "XXL") }
    func testTextSizeXXXLarge() throws { try sweep("xxxLarge", size: "XXXL") }
    func testTextSizeAX1() throws { try sweep("AX1", size: "AccessibilityM") }
    func testTextSizeAX3() throws { try sweep("AX3", size: "AccessibilityXL") }
    func testTextSizeAX5() throws { try sweep("AX5", size: "AccessibilityXXXL") }

    // Bold Text, on its own and with big text (bold glyphs are wider, so this is where numbers wrap first)
    func testBoldText() throws { try sweep("bold", size: "L", extra: ["-forceBoldText", "YES"]) }
    func testBoldTextXXXLarge() throws { try sweep("bold xxxLarge", size: "XXXL", extra: ["-forceBoldText", "YES"]) }

    // Display Zoom: a 6.1" iPhone zoomed is 320 pt wide, a Pro Max zoomed 375
    func testDisplayZoom320() throws { try sweep("zoom320", size: "L", extra: ["-forceWidth", "320"]) }
    func testDisplayZoom320XLarge() throws { try sweep("zoom320 xLarge", size: "XL", extra: ["-forceWidth", "320"]) }
    func testDisplayZoom375XXXLarge() throws { try sweep("zoom375 xxxLarge", size: "XXXL", extra: ["-forceWidth", "375"]) }

    // Appearance
    func testDarkMode() throws { try sweep("dark", size: "L", extra: ["-forceAppearance", "dark"]) }
    func testDarkModeXXXLarge() throws { try sweep("dark xxxLarge", size: "XXXL", extra: ["-forceAppearance", "dark"]) }
    func testLightMode() throws { try sweep("light", size: "L", extra: ["-forceAppearance", "light"]) }
}

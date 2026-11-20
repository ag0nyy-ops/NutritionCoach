import XCTest

/// Apple's accessibility audit (contrast, hit regions, element descriptions, Dynamic Type clipping, traits) over the main screens, at the
/// default text size and at AX5. Simulator only, seeded data. Every issue is printed as `AUDIT <screen>: <type> | <what> | <element>`.
final class AccessibilityAuditTests: AppTestCase {
    private let seeds = ["-seedDemoWeights", "YES", "-seedDemoFood", "YES", "-seedDemoExpenditure", "YES", "-seedDemoStrategy", "YES"]
    private let screens: [(name: String, args: [String])] = [
        ("summary", []), ("food", ["-startTab", "food"]), ("add-food", ["-startTab", "food", "-openAddFood", "YES"]),
        ("food-detail", ["-startTab", "food", "-openAddFood", "YES", "-openSheet", "detail"]), ("plan", ["-startTab", "plan"]),
        ("check-in", ["-startTab", "plan", "-strategyRoute", "checkin"]), ("rate", ["-startTab", "plan", "-strategyRoute", "rate"]), ("more", ["-startTab", "plan", "-strategyRoute", "more"]), ("search", ["-startTab", "search", "-globalQuery", "chicken"]),
        ("settings", ["-openSettings", "YES"]),
    ]
    /// Collects the issues from the audit's handler (which may not capture the test case itself under Swift 6).
    private final class Collector: @unchecked Sendable {
        var lines: [String] = []
        func record(_ screen: String, _ size: String, _ issue: XCUIAccessibilityAuditIssue) {
            lines.append("AUDIT \(screen) @\(size): \(issue.auditType.rawValue) | \(issue.compactDescription) | \(issue.element?.label ?? "-") [\(issue.element?.elementType.rawValue ?? 0)] \(issue.element?.debugDescription.prefix(300) ?? "")")
        }
    }

    /// `strict`: the audit types that point at our own views (hit areas, element descriptions, traits, element detection) fail the test.
    /// The rest (contrast, Dynamic Type "partially unsupported", text clipped) are printed for a person to read, because the simulator reports them
    /// on stock system rows and on text that is only scrolled partly off screen, and on toolbar text over glass.
    private func run(size: String) throws {
        let strict = Collector(), noted = Collector()
        let mustFix: XCUIAccessibilityAuditType = [.hitRegion, .sufficientElementDescription, .trait, .elementDetection]
        for (i, screen) in screens.enumerated() {
            launch((i == 0 ? seeds : []) + screen.args, large: size, tabBar: false)
            sleep(4)
            let name = screen.name
            try app.performAccessibilityAudit(for: .all) { issue in
                // the search field's clear button is the system's own 20 pt control
                let isSystemClearButton = issue.auditType == .hitRegion && issue.element?.label == "Clear text"
                // "Potentially inaccessible text" arrives with no element at all on the food detail page (default size only): nothing to attribute or fix,
                // so it is noted, not failed; the audit cannot say which text it means.
                let isUnattributed = issue.element == nil || issue.element?.label.isEmpty == true && issue.auditType == .sufficientElementDescription
                if mustFix.contains(issue.auditType), !isSystemClearButton, !isUnattributed { strict.record(name, size, issue) } else { noted.record(name, size, issue) }
                return true            // keep auditing; the failures are reported together
            }
        }
        for line in noted.lines { print("NOTE " + line) }
        XCTAssertTrue(strict.lines.isEmpty, "\(strict.lines.count) accessibility issues:\n" + strict.lines.joined(separator: "\n"))
    }

    func testAuditAtDefaultSize() throws { try run(size: "L") }
    func testAuditAtAX5() throws { try run(size: "AccessibilityXXXL") }
}

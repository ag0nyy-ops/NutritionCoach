import XCTest

/// Shared helpers. The tests run in the SIMULATOR against whatever is in its app group container
/// (a copy of the real data, or seeded data), never against a phone.
class AppTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// Launch with navigation / seed flags (same DEBUG flags the screenshot scripts use).
    func launch(_ args: [String] = [], large: String = "L", tabBar: Bool = true, allCards: Bool = true) {
        // Summary shows every card unless a test is about the layout itself (the shipping default is rings, trend weight, expenditure)
        app.launchArguments = args + (allCards ? ["-summaryLayoutAll", "YES"] : []) + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(large)", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        if tabBar { XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 20), "the app did not show its tab bar") }
        else { XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 20), "the app did not show a navigation bar") }
    }

    override func tearDown() {
        if let r = testRun, !r.hasSucceeded, app.state == .runningForeground { dumpElements("AFTER FAILURE in \(name)") }
        super.tearDown()
    }

    /// Prints the visible elements (type|label|value) so a failure can be diagnosed from the log.
    func dumpElements(_ title: String) {
        var out = ["=== \(title)"]
        for (t, label) in [(XCUIElement.ElementType.button, "button"), (.staticText, "text"), (.textField, "field"), (.searchField, "search"), (.switch, "switch"), (.segmentedControl, "segmented"), (.slider, "slider"), (.alert, "alert"), (.sheet, "sheet")] {
            for e in app.descendants(matching: t).allElementsBoundByIndex.prefix(70) where e.exists { out.append("\(label)|\(e.label)|\(e.value ?? "")") }
        }
        print(out.joined(separator: "\n"))
    }

    func tab(_ name: String) { app.tabBars.buttons[name].tap() }

    @discardableResult func wait(_ el: XCUIElement, _ t: TimeInterval = 8, _ msg: String = "") -> XCUIElement {
        XCTAssertTrue(el.waitForExistence(timeout: t), msg.isEmpty ? "missing: \(el)" : msg)
        return el
    }

    /// Any element (static text, button, cell) whose label contains `text`.
    func any(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    /// All visible static-text labels, for number-agreement checks.
    var texts: [String] { app.staticTexts.allElementsBoundByIndex.map { $0.label } }
}

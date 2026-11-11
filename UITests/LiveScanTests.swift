import XCTest

/// The live label scanner, driven without a camera: `-scanDemoLabel us|eu` feeds recorded Nutrition Facts rows (with a couple of misread frames)
/// through the real stabiliser, panel detector and confirm screen. Simulator only; the camera parts are checked on a phone.
final class LiveScanTests: AppTestCase {
    private func openScanner(_ extra: [String]) { launch(["-startTab", "food", "-openAddFood", "YES"] + extra, tabBar: false) }

    func testUSLabelReachesTheEditableConfirmScreenOnlyOnceStable() {
        openScanner(["-openSheet", "label", "-scanDemoLabel", "us"])
        XCTAssertTrue(wait(any("Reading the label"), 12, "a panel should be detected and shown as being read").exists)
        XCTAssertTrue(wait(any("Read from the label"), 25, "a stable reading should open the confirm screen").exists)
        XCTAssertTrue(app.textFields["Name"].exists, "the confirm screen is the editable food form")
        let cal = app.textFields.matching(NSPredicate(format: "value == '230'")).firstMatch
        XCTAssertTrue(cal.waitForExistence(timeout: 5), "calories should read 230 (the one misread frame, 280, must not get through)")
        shot("label-confirm-us")
    }

    func testPer100gLabelIsDetectedAndSaysSo() {
        openScanner(["-openSheet", "label", "-scanDemoLabel", "eu"])
        XCTAssertTrue(wait(any("per 100 g"), 25, "a per-100 g label should say so on the confirm screen").exists)
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == '250'")).firstMatch.waitForExistence(timeout: 5), "kcal, not the 1046 kJ")
        shot("label-confirm-eu")
    }

    func testFailedBarcodeAsksForTheLabelAndSavesItUnderTheBarcodeForNextTime() {
        let code = "4006381333931"
        openScanner(["-openSheet", "barcode", "-scanBarcode", code, "-scanOffline", "YES", "-scanDemoLabel", "us"])
        let barcodeField = app.textFields["Barcode (optional)"]
        XCTAssertTrue(wait(barcodeField, 30, "the confirm screen should open").exists)
        XCTAssertEqual(barcodeField.value as? String, code, "the label is saved under the barcode that failed")
        let name = app.textFields["Name"]; name.tap(); name.typeText("Scan test bar")
        app.buttons["Save"].firstMatch.tap()
        sleep(2)
        app.terminate()
        // next time, with no network at all, the same barcode is found in the library
        openScanner(["-openSheet", "barcode", "-scanBarcode", code, "-scanOffline", "YES"])
        XCTAssertTrue(wait(any("Found"), 20, "the saved food should be found offline by its barcode").exists)
        XCTAssertTrue(any("Scan test bar").exists)
    }

    func testStalledScanShowsADismissibleHintAfterAboutFiveSeconds() {
        openScanner(["-openSheet", "label"])
        sleep(2)
        XCTAssertFalse(any("Wipe the camera lens").exists, "nothing before the scan has stalled")
        let hint = any("Wipe the camera lens")
        XCTAssertTrue(hint.waitForExistence(timeout: 12), "after ~5 s without reading anything a hint should appear")
        let dismiss = app.buttons["Dismiss hint"]
        XCTAssertTrue(dismiss.exists); dismiss.tap()
        sleep(1)
        XCTAssertFalse(any("Wipe the camera lens").exists, "dismissed hints stay away")
        shot("hint")
    }
}

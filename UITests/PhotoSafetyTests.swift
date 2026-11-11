import XCTest

/// Private Cloud Compute crashes the app when the entitlement is missing, so the setting is hidden without it and nothing may construct the model.
final class PhotoSafetyTests: AppTestCase {
    func testThePrivateCloudComputeRowIsNotOfferedWithoutTheEntitlement() {
        launch(["-openSettings", "YES"], tabBar: false)
        wait(app.navigationBars["Settings"], 10)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Food Logging'")).firstMatch
        for _ in 0..<4 where !row.exists || !row.isHittable { app.swipeUp() }
        wait(row, 5).tap()
        XCTAssertTrue(wait(any("Meal Names"), 8).exists, "the Food Logging screen should open")
        XCTAssertFalse(any("Private Cloud Compute").exists, "no toggle for a feature this build isn't entitled to")
    }

    func testPhotoFlowWithTheSettingForcedOnDoesNotCrash() {
        launch(["-startTab", "food", "-openAddFood", "YES", "-openSheet", "photo", "-photoDemo", "YES", "-photoCloudOn", "YES"], tabBar: false)
        // the demo image runs through the whole pipeline; the app must still be here afterwards, on a result or a failure screen
        XCTAssertTrue(any("Read by").waitForExistence(timeout: 30) || any("Try Again").waitForExistence(timeout: 5) || any("Nothing recognis").waitForExistence(timeout: 5) || app.buttons["Close"].exists)
        XCTAssertEqual(app.state, .runningForeground)
    }
}

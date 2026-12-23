import XCTest
@testable import NutritionCore

final class ScanCameraPickTests: XCTestCase {
    private typealias C = ScanCameraPick.Candidate
    private let triple = C(id: "triple", lens: .triple, isBack: true, hasTorch: true)
    private let dualWide = C(id: "dualWide", lens: .dualWide, isBack: true, hasTorch: true)
    private let wide = C(id: "wide", lens: .wide, isBack: true, hasTorch: true)
    private let ultraWide = C(id: "ultra", lens: .other, isBack: true, hasTorch: true)
    private let front = C(id: "front", lens: .wide, isBack: false, hasTorch: false)

    func test_theCameraTheSystemSaysIsInUseWins() {
        XCTAssertEqual(ScanCameraPick.pick(userPreferred: dualWide, systemPreferred: triple, discovered: [triple, dualWide, wide])?.id, "dualWide")
        XCTAssertEqual(ScanCameraPick.pick(userPreferred: nil, systemPreferred: triple, discovered: [wide])?.id, "triple")
    }

    func test_aFrontOrLoneUltraWidePreferenceIsSkipped() {
        XCTAssertEqual(ScanCameraPick.pick(userPreferred: front, systemPreferred: ultraWide, discovered: [wide, dualWide])?.id, "dualWide")
    }

    func test_discoveryPrefersVirtualDevicesOverThePlainWideCamera() {
        // the plain wide camera is what AVCaptureDevice.default(for: .video) returns: the one whose torch froze the feed
        XCTAssertEqual(ScanCameraPick.pick(userPreferred: nil, systemPreferred: nil, discovered: [wide, triple, dualWide])?.id, "triple")
        XCTAssertEqual(ScanCameraPick.pick(userPreferred: nil, systemPreferred: nil, discovered: [wide, front])?.id, "wide")
        XCTAssertNil(ScanCameraPick.pick(userPreferred: nil, systemPreferred: nil, discovered: [front]))
    }
}

final class TorchSyncTests: XCTestCase {
    func test_onlyChangesTheDeviceWhenItDisagrees() {
        var t = TorchSync()
        XCTAssertNil(t.change(deviceIsOn: false, available: true), "off and off: leave the device alone")
        t.wanted = true
        XCTAssertEqual(t.change(deviceIsOn: false, available: true), true)
        XCTAssertNil(t.change(deviceIsOn: true, available: true), "a view update with the torch already on doesn't touch the device")
    }

    func test_aTorchTheSystemTurnedOffComesBackOnTheNextSync() {
        var t = TorchSync(); t.wanted = true
        XCTAssertEqual(t.change(deviceIsOn: false, available: true), true, "after a scanner restart the torch is off again, so it's re-applied")
    }

    func test_anUnavailableTorchIsNotForced() {
        var t = TorchSync(); t.wanted = true
        XCTAssertNil(t.change(deviceIsOn: false, available: false))
        t.wanted = false
        XCTAssertNil(t.change(deviceIsOn: false, available: false))
    }
}

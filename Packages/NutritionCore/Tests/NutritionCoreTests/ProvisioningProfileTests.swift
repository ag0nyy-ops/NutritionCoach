import XCTest
@testable import NutritionCore

final class ProvisioningProfileTests: XCTestCase {
    private func profile(entitlements: String) -> Data {
        // binary junk, then the XML plist, then more junk: how a signed profile looks
        var d = Data([0x30, 0x82, 0x0a, 0xff, 0x06, 0x09])
        d.append(Data("""
        <?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Name</key><string>x</string><key>Entitlements</key><dict>\(entitlements)</dict></dict></plist>
        """.utf8))
        d.append(Data([0x00, 0x01, 0xfe, 0xff]))
        return d
    }

    func test_presentEntitlementIsFound() {
        let d = profile(entitlements: "<key>com.apple.developer.private-cloud-compute</key><true/><key>get-task-allow</key><true/>")
        XCTAssertTrue(ProvisioningProfile.has("com.apple.developer.private-cloud-compute", in: d))
        XCTAssertTrue(ProvisioningProfile.has("get-task-allow", in: d))
    }
    func test_missingOrFalseEntitlementIsNotFound() {
        let d = profile(entitlements: "<key>get-task-allow</key><true/><key>com.apple.developer.private-cloud-compute</key><false/>")
        XCTAssertFalse(ProvisioningProfile.has("com.apple.developer.private-cloud-compute", in: d))
        XCTAssertFalse(ProvisioningProfile.has("com.apple.security.application-groups", in: d))
    }
    func test_noProfileMeansNoEntitlements() {
        XCTAssertFalse(ProvisioningProfile.has("com.apple.developer.private-cloud-compute", in: nil))        // simulator / App Store
        XCTAssertFalse(ProvisioningProfile.has("x", in: Data([1, 2, 3])))
    }
}

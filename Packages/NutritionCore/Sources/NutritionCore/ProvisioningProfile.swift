import Foundation

/// Reads the entitlements out of an `embedded.mobileprovision` blob (a signed CMS envelope around an XML plist).
/// Development, TestFlight and ad-hoc builds carry one; the simulator and App Store builds do not, so a missing profile reads as "no entitlements".
public enum ProvisioningProfile {
    public static func entitlements(from data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)), let end = data.range(of: Data("</plist>".utf8), options: .backwards), start.lowerBound < end.upperBound else { return nil }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let root = (try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil)) as? [String: Any] else { return nil }
        return root["Entitlements"] as? [String: Any]
    }

    public static func has(_ key: String, in data: Data?) -> Bool {
        guard let data, let e = entitlements(from: data), let v = e[key] else { return false }
        if let b = v as? Bool { return b }
        return true                       // an array or string value (e.g. an app-group list) counts as present
    }
}

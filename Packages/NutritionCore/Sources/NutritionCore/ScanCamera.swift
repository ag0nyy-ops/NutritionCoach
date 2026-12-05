import Foundation

/// Picks the capture device the scanner's torch, tap to focus and lens readings go through.
///
/// DataScannerViewController streams from a multi-camera *virtual* device (triple or dual wide), so it can
/// switch to the ultra wide lens for close-ups. `AVCaptureDevice.default(for: .video)` is the plain wide
/// camera, a different device: locking it and turning its torch on while the scanner runs freezes the
/// scanner's feed. So the app asks for the camera the system says is in use first, then the back virtual
/// devices, and only falls back to the plain wide camera when nothing better exists.
public enum ScanCameraPick {
    public enum Lens: Int, Sendable, Comparable {
        case triple, dualWide, dual, wide, other
        public static func < (a: Lens, b: Lens) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Candidate: Equatable, Sendable {
        public var id: String
        public var lens: Lens
        public var isBack: Bool
        public var hasTorch: Bool
        public init(id: String, lens: Lens, isBack: Bool, hasTorch: Bool) { self.id = id; self.lens = lens; self.isBack = isBack; self.hasTorch = hasTorch }
    }

    /// `userPreferred` and `systemPreferred` are AVCaptureDevice.userPreferredCamera / systemPreferredCamera:
    /// on iOS 17 and later those are what the scanner opens. They only count when they are a back camera
    /// that isn't a lone ultra wide or telephoto lens. Otherwise the best back device from discovery wins.
    public static func pick(userPreferred: Candidate?, systemPreferred: Candidate?, discovered: [Candidate]) -> Candidate? {
        for c in [userPreferred, systemPreferred] { if let c, c.isBack, c.lens != .other { return c } }
        return discovered.filter { $0.isBack && $0.lens != .other }.min { $0.lens < $1.lens }
    }
}

/// The torch as the scanner screen wants it versus what the device reports, so a view update, a scanner
/// restart or the system switching the torch off never leaves the button and the light disagreeing.
public struct TorchSync: Equatable, Sendable {
    public var wanted = false
    public init() {}
    /// What to set the device to, or nil when it already matches. A torch that isn't available (the phone
    /// is too hot, or the device has none) is never forced: the next call tries again.
    public func change(deviceIsOn: Bool, available: Bool) -> Bool? {
        guard available, deviceIsOn != wanted else { return nil }
        return wanted
    }
}

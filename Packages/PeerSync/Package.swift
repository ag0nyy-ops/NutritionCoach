// swift-tools-version: 6.2
import PackageDescription

// Phone <-> Mac sync over the local network for the health apps (Nutrition, Liquid). No iCloud, no App Group, no entitlement:
// works on a free Personal Team. Every app copies this folder as is, like HealthDesign. README.md explains the design.
let package = Package(
    name: "PeerSync",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "PeerSync", targets: ["PeerSync"])],
    targets: [
        .target(name: "PeerSync"),
        .testTarget(name: "PeerSyncTests", dependencies: ["PeerSync"]),
    ],
    // Network.framework callbacks hop to the main actor by hand; Swift 5 mode keeps any Sendable gaps in Apple's SDK as warnings.
    swiftLanguageModes: [.v5]
)

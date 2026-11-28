// swift-tools-version: 6.2
import PackageDescription

// One way for the health apps (Nutrition, Liquid, Workout, Smart Alarm) to read and write Apple Health.
//
// HealthSyncCore: the types, the source tags, de-duplication and a mock store. Foundation only, so
//   `swift test` runs on any Mac (and Linux) without a device or HealthKit.
// HealthSync: the HealthKit backend, authorization and background delivery. Re-exports HealthSyncCore,
//   so apps only `import HealthSync`.
let package = Package(
    name: "HealthSync",
    platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
    products: [
        .library(name: "HealthSync", targets: ["HealthSync"]),
        .library(name: "HealthSyncCore", targets: ["HealthSyncCore"]),
    ],
    targets: [
        .target(name: "HealthSyncCore"),
        .target(name: "HealthSync", dependencies: ["HealthSyncCore"]),
        .testTarget(name: "HealthSyncCoreTests", dependencies: ["HealthSyncCore"]),
        // Checks every identifier and unit against the real HealthKit types. Runs on a Mac (HealthKit links there, even though
        // Health data isn't available), skipped where HealthKit doesn't exist.
        .testTarget(name: "HealthSyncTests", dependencies: ["HealthSync"]),
    ]
)

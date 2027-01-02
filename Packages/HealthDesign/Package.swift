// swift-tools-version: 6.2
import PackageDescription

// The shared look for the health apps (Nutrition, Workout, Liquid, Smart Alarm): tokens and SwiftUI components.
// Every app copies this folder as is. The design notes behind it are in HEALTH_APPS.md.
let package = Package(
    name: "HealthDesign",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "HealthDesign", targets: ["HealthDesign"])],
    targets: [
        .target(name: "HealthDesign"),
        .testTarget(name: "HealthDesignTests", dependencies: ["HealthDesign"]),
    ]
)

// swift-tools-version: 6.2
import PackageDescription

// Pure math (trend weight, later expenditure + targets). No Apple-framework deps, so it's
// unit-testable anywhere and shareable with the separate workout app.
let package = Package(
    name: "NutritionCore",
    platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
    products: [.library(name: "NutritionCore", targets: ["NutritionCore"])],
    targets: [
        .target(name: "NutritionCore", resources: [.process("Resources")]),
        .testTarget(name: "NutritionCoreTests", dependencies: ["NutritionCore"], resources: [.copy("Golden")]),
    ]
)

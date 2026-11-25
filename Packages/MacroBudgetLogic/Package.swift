// swift-tools-version: 6.2
import PackageDescription

// The logic behind the Food tab: what's left of today's budget, which foods fit it, and when the log jumps back to today.
// No SwiftUI or SwiftData, so `swift test` runs it on its own.
let package = Package(
    name: "MacroBudgetLogic",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "MacroBudgetLogic", targets: ["MacroBudgetLogic"])],
    dependencies: [.package(path: "../NutritionCore")],
    targets: [
        .target(name: "MacroBudgetLogic", dependencies: [.product(name: "NutritionCore", package: "NutritionCore")]),
        .testTarget(name: "MacroBudgetLogicTests", dependencies: ["MacroBudgetLogic", .product(name: "NutritionCore", package: "NutritionCore")]),
    ]
)

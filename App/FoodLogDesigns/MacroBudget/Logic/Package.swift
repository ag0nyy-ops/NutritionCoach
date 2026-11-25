// swift-tools-version: 6.2
import PackageDescription

// Pure logic behind food log design 4 (macro budget first): what's left of today's budget, which foods fit it,
// and when the log should jump back to today. No SwiftUI or SwiftData, so `swift test` runs it anywhere.
let package = Package(
    name: "MacroBudgetLogic",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "MacroBudgetLogic", targets: ["MacroBudgetLogic"])],
    dependencies: [.package(path: "../../../../Packages/NutritionCore")],
    targets: [
        .target(name: "MacroBudgetLogic", dependencies: [.product(name: "NutritionCore", package: "NutritionCore")]),
        .testTarget(name: "MacroBudgetLogicTests", dependencies: ["MacroBudgetLogic", .product(name: "NutritionCore", package: "NutritionCore")]),
    ]
)

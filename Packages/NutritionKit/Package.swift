// swift-tools-version: 6.2
import PackageDescription

// SwiftData models + HealthKit bridge. Needs Xcode (SwiftData macros).
let package = Package(
    name: "NutritionKit",
    platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
    products: [.library(name: "NutritionModels", targets: ["NutritionModels"]), .library(name: "NutritionShared", targets: ["NutritionShared"])],
    dependencies: [.package(path: "../NutritionCore")],
    targets: [
        .target(name: "NutritionShared", dependencies: [.product(name: "NutritionCore", package: "NutritionCore")]),
        .target(name: "NutritionModels", dependencies: ["NutritionShared", .product(name: "NutritionCore", package: "NutritionCore")]),
        .testTarget(name: "NutritionModelsTests", dependencies: ["NutritionModels", .product(name: "NutritionCore", package: "NutritionCore")],
                    resources: [.copy("Fixtures")]),
    ]
)

import SwiftUI

@main
struct NutritionWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup { TodayView().environment(model) }
    }
}

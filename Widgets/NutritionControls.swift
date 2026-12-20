import SwiftUI
import WidgetKit
import AppIntents
import NutritionModels

// Control Center controls (also usable on the Lock Screen and the Action button). Each one opens the app on the right sheet; the
// calories-left control also shows what's left, from the same snapshot the widgets read.

struct LogFoodControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlKinds.logFood) {
            ControlWidgetButton(action: OpenAddFoodIntent()) { Label("Log Food", systemImage: "fork.knife") }
        }
        .displayName("Log Food")
        .description("Opens Add Food in Nutrition, set to the meal for this time of day.")
    }
}

struct LogWeightControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlKinds.logWeight) {
            ControlWidgetButton(action: OpenLogWeightIntent()) { Label("Log Weight", systemImage: "scalemass.fill") }
        }
        .displayName("Log Weight")
        .description("Opens Log Weight in Nutrition.")
    }
}

/// Shows calories left today; tapping it opens Add Food.
struct CaloriesLeftControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: ControlKinds.caloriesLeft, provider: CaloriesLeftValue()) { text in
            ControlWidgetButton(action: OpenAddFoodIntent()) { Label(text, systemImage: "flame.fill") }
        }
        .displayName("Calories Left")
        .description("What's left of today's calorie target. Tap to log food.")
    }
}

struct CaloriesLeftValue: ControlValueProvider {
    var previewValue: String { "1,018 kcal left" }
    func currentValue() async throws -> String {
        guard let snap = WidgetSnapshotStore.load() else { return "Open Nutrition" }
        guard let left = snap.kcalLeft() else { return "\(Int(snap.asOf(.now).eatenKcal.rounded()).formatted()) kcal eaten" }
        return "\(Int(abs(left).rounded()).formatted()) kcal \(left < 0 ? "over" : "left")"
    }
}

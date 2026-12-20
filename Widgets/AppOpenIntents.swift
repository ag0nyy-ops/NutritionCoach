import AppIntents
import Foundation
import NutritionModels

/// Screens a Shortcut, a Control Center control or a widget button can open. Compiled into the app and the widget extension: the system
/// needs to see the intent in the extension to show the control, and runs it in the app, which opens first (`openAppWhenRun`).
/// The intent only leaves a note in the shared defaults; the app reads it when it comes to the front and shows the sheet.
enum PendingAction: String {
    case addFood, addWeight

    /// Posted in the app when an intent leaves a note, in case the app was already in front (no scene change to notice it by).
    static let requested = Notification.Name("NutritionPendingActionRequested")

    @MainActor static func request(_ a: PendingAction) {
        SharedStore.defaults.set(a.rawValue, forKey: SettingsKey.pendingAction)
        NotificationCenter.default.post(name: requested, object: nil)
    }
    /// Reads and clears the note, so a sheet opens once per tap.
    static func take() -> PendingAction? {
        let d = SharedStore.defaults
        guard let raw = d.string(forKey: SettingsKey.pendingAction), let a = PendingAction(rawValue: raw) else { return nil }
        d.removeObject(forKey: SettingsKey.pendingAction)
        return a
    }
}

struct OpenAddFoodIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Food"
    static let description = IntentDescription("Opens Nutrition on Add Food, set to the meal for this time of day.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        PendingAction.request(.addFood)
        return .result()
    }
}

struct OpenLogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Weight"
    static let description = IntentDescription("Opens Nutrition on Log Weight.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        PendingAction.request(.addWeight)
        return .result()
    }
}

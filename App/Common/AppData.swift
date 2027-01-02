import SwiftData
import NutritionModels

/// One database container for the whole app process. The windows and the App Intents (Shortcuts, Siri, widget and Control Center buttons)
/// all run in this process, so they share it instead of each opening the store.
@MainActor enum AppData {
    static let container: Result<ModelContainer, Error> = Result(catching: { try SharedStore.makeContainer() })
}

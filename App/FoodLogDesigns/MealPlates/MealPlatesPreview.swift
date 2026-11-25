#if DEBUG
import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Xcode canvas for the meal plates log: an in-memory store with a target, a few foods today and yesterday.
@MainActor enum MealPlatesPreview {
    static func container() -> ModelContainer {
        let c = try! SharedStore.makeContainer(inMemory: true)
        let ctx = c.mainContext
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!

        ctx.insert(DailyTarget(effectiveFrom: cal.date(byAdding: .day, value: -30, to: today)!, kcal: 2400, protein: 180, carbs: 250, fat: 75))

        func food(_ name: String, _ kcal: Double, _ p: Double, _ c: Double, _ f: Double, serving: Double, label: String) -> FoodItem {
            let k = 100 / serving
            let item = FoodItem(name: name, per100g: Nutrition(kcal: kcal * k, protein: p * k, carbs: c * k, fat: f * k), servingGrams: serving, servingLabel: label)
            ctx.insert(item)
            return item
        }
        let eggs = food("Eggs", 72, 6.3, 0.4, 4.8, serving: 50, label: "1 large")
        let toast = food("Sourdough toast", 120, 4, 23, 1, serving: 45, label: "1 slice")
        let yogurt = food("Greek yogurt", 130, 23, 9, 0, serving: 200, label: "1 cup")
        let chicken = food("Chicken breast", 187, 35, 0, 4, serving: 113, label: "4 oz")
        let rice = food("White rice", 205, 4, 45, 0.4, serving: 158, label: "1 cup")
        let bar = food("Protein bar", 200, 20, 22, 7, serving: 60, label: "1 bar")

        func log(_ f: FoodItem, _ servings: Double, _ meal: Meal, _ day: Date, hour: Int) {
            let at = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day)!
            let e = LogEntry(food: f, grams: f.servingGrams * servings, meal: meal, timestamp: at)
            e.unit = .servings; e.amount = servings; e.servings = servings
            f.useCount += 1
            ctx.insert(e)
        }
        log(eggs, 3, .breakfast, today, hour: 8); log(toast, 2, .breakfast, today, hour: 8)
        log(chicken, 1.5, .lunch, today, hour: 13); log(rice, 1, .lunch, today, hour: 13)
        log(yogurt, 1, .breakfast, yesterday, hour: 8); log(eggs, 2, .breakfast, yesterday, hour: 8)
        log(chicken, 1, .dinner, yesterday, hour: 19); log(rice, 1, .dinner, yesterday, hour: 19); log(bar, 1, .snacks, yesterday, hour: 16)
        try? ctx.save()
        return c
    }
}

#Preview("Meal plates") {
    FoodLogDesign3MealPlates()
        .environment(AppRouter())
        .healthAccent(.nutrition)
        .modelContainer(MealPlatesPreview.container())
}
#endif

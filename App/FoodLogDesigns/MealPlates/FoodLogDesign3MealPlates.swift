import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Food log design 3: meal plates. Each meal is a plate (a card) with a macro ring; foods sit on it as chips you can drag to another plate,
/// and each plate's + opens an inline tray to type a food (matched against the food database), scan a barcode or scan a label.
///
/// Self-contained: needs only a model container and an `AppRouter` in the environment (the scanner reads it).
/// Coming back after 30 idle minutes, or on a new calendar day, puts the log on today (`MealPlatesDayRule`).
struct FoodLogDesign3MealPlates: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var session = PlatesSession()

    private var calendar: Calendar { .current }
    private var isToday: Bool { calendar.isDateInToday(day) }

    var body: some View {
        NavigationStack {
            PlatesDayView(day: day, logDay: { resolveDay() }, touch: { session.touch() })
                .id(day)
                .background(Color.page)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .simultaneousGesture(daySwipe)
        }
        .onAppear { resolveDay() }
        .onDisappear { session.touch() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { resolveDay() } else { session.touch() }      // leaving the app starts the idle clock
        }
        // Search's "show this day" sets the router's day: an explicit pick, so it counts as use.
        .onChange(of: router.logDay) { _, d in
            let start = calendar.startOfDay(for: d)
            if start != day { session.touch(); day = start }
        }
    }

    /// Applies the 30 min / new day rule and returns the day to log into.
    @discardableResult private func resolveDay() -> Date {
        let d = session.resolve(showing: day)
        if d != day { withAnimation(.snappy) { day = d } }
        if router.logDay != d { router.logDay = d }
        return d
    }

    private func go(_ delta: Int) {
        session.touch()
        guard let d = calendar.date(byAdding: .day, value: delta, to: day) else { return }
        withAnimation(.snappy) { day = calendar.startOfDay(for: d) }
        router.logDay = day
    }

    private var title: String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button { go(-1) } label: { Image(systemName: "chevron.left") }
                .tint(.primary).accessibilityLabel("Previous day")
            Button { go(1) } label: { Image(systemName: "chevron.right") }
                .tint(.primary).accessibilityLabel("Next day")
        }
        if !isToday {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Today") { session.touch(); withAnimation(.snappy) { day = calendar.startOfDay(for: .now) }; router.logDay = day }
                    .tint(.primary)
            }
        }
    }

    /// A long horizontal swipe on the page changes day (chips keep their own drag).
    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 40)
            .onEnded { v in
                guard abs(v.translation.width) > 120, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                go(v.translation.width < 0 ? 1 : -1)
            }
    }
}

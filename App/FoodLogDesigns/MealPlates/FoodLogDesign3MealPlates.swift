import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Food log design 3: meal plates. Each meal is a plate (a card) with a macro ring; foods sit on it as chips you can drag to another plate,
/// and each plate's + opens an inline tray to type a food (matched against the food database), scan a barcode or scan a label.
///
/// Self-contained: needs only a model container and an `AppRouter` in the environment. The day comes from `router.logDay`, and every
/// add goes through `router.freshLogDay()`, so after 30 idle minutes or on a new calendar day it logs into today (`MealPlatesDayRule`).
/// Only a past day you picked on purpose, shown with a banner, takes new food.
struct FoodLogDesign3MealPlates: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    private var calendar: Calendar { .current }
    private var day: Date { calendar.startOfDay(for: router.logDay) }
    private var isToday: Bool { calendar.isDateInToday(day) }

    var body: some View {
        NavigationStack {
            PlatesDayView(day: day, logDay: { fresh() }, touch: { router.touchLogDay() })
                .id(day)
                .healthPage()
                .safeAreaInset(edge: .top, spacing: 0) { if !isToday { pastDayBanner } }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .simultaneousGesture(daySwipe)
        }
        .onAppear { fresh() }
        .onDisappear { router.touchLogDay() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { fresh() } else { router.touchLogDay() }      // leaving the app starts the idle clock
        }
    }

    /// Applies the 30 min / new day rule and returns the day to log into.
    @discardableResult private func fresh() -> Date {
        withAnimation(Theme.Motion.snappy) { router.freshLogDay() }
    }

    private func go(_ delta: Int) {
        guard let d = calendar.date(byAdding: .day, value: delta, to: day) else { return }
        withAnimation(Theme.Motion.snappy) { router.pickLogDay(d) }
    }

    private func goToday() { withAnimation(Theme.Motion.snappy) { router.pickLogDay(.now) } }

    private var title: String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// A day other than today is always labeled, so nothing is added to it by accident.
    private var pastDayBanner: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "calendar.badge.clock").foregroundStyle(Theme.Palette.caloriesOver)
            Text("Adding to \(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))")
                .font(Theme.Typography.footnote.weight(.semibold))
            Spacer(minLength: Theme.Spacing.xxs)
            Button("Back to today", action: goToday)
                .font(Theme.Typography.footnote.weight(.semibold)).buttonStyle(.borderless)
                .frame(minHeight: Theme.Spacing.rowMinHeight)
        }
        .padding(.horizontal, Theme.Spacing.screenMargin)
        .background(Theme.Palette.caloriesOver.opacity(0.15))
        .background(.regularMaterial)
        .accessibilityElement(children: .combine)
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
                Button("Today", action: goToday).tint(.primary)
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

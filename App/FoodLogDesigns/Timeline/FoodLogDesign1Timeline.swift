import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Food log, design 1: the timeline.
///
/// The day is one vertical, time-stamped feed of everything eaten, oldest at the top and the newest right above "now". Meals are soft
/// labels on the rail, not boxes. A slim day summary stays pinned to the top, and the place to log the next food is the end of the feed:
/// type it ("2 eggs"), scan a barcode, or scan a label.
///
/// Self-contained: everything it draws lives in this folder. It logs through `FoodRepository` and the app's own scanner and food screens,
/// and keeps `AppRouter.logDay` on today once it goes stale (`TimelineLogSession`).
struct FoodLogDesign1Timeline: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var session = TimelineLogSession()

    private var calendar: Calendar { .current }
    private var isToday: Bool { calendar.isDateInToday(router.logDay) }

    var body: some View {
        NavigationStack {
            TimelineDayFeed(day: router.logDay, session: session)
                .id(router.logDay)                       // a fresh feed (and fresh queries) for each day
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { dayToolbar }
        }
        .onAppear { session.refresh(router) }
        .onDisappear { session.touch(router) }           // leaving the log is the last time it was used
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: session.refresh(router)
            default: if router.tab == .food { session.touch(router) }
            }
        }
        .task {
            // catches midnight (and 30 idle minutes) while the log stays on screen
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                session.refresh(router, touch: false)
            }
        }
    }

    @ToolbarContentBuilder private var dayToolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: Theme.Spacing.lg) {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous day")
                Text(TimelineDayTitle.title(router.logDay))
                    .font(Theme.Typography.cardTitle)
                    .contentTransition(.numericText())
                    .frame(minWidth: 96)
                    .accessibilityAddTraits(.isHeader)
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(isToday)
                    .accessibilityLabel("Next day")
            }
            .tint(.primary)
        }
        if !isToday {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Today") { go(to: .now) }.tint(.primary)
            }
        }
    }

    private func shift(_ days: Int) {
        guard let d = calendar.date(byAdding: .day, value: days, to: router.logDay) else { return }
        go(to: min(d, .now))
    }

    private func go(to date: Date) {
        withAnimation(Theme.Motion.snappy) { router.logDay = calendar.startOfDay(for: date) }
        session.touch(router)
    }
}

enum TimelineDayTitle {
    static func title(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

import SwiftUI
import Combine
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic
import HealthDesign

/// Food log design 4: macro budget first.
///
/// The top half is what's left today (calories, protein, carbs, fat) as draining budget bars. Under it, foods you log
/// often that still fit what's left, one tap to log. Then the ways to add something new (type it, scan a barcode, scan a
/// label), and the day's entries, folded away until you want them.
///
/// The log never hands a new entry to a stale day: idle 30 minutes, or past midnight since you last touched it, and it
/// reloads to today (see `StaleDayGuard`).
struct FoodLogDesign4MacroBudget: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var meal = FoodRepository.defaultMeal()
    @State private var lastActive: Date?
    @State private var reset: MB4Reset?
    @State private var path = NavigationPath()
    @State private var scan: MB4Scan?

    var body: some View {
        NavigationStack(path: $path) {
            MacroBudgetPage(day: day, meal: $meal, reset: reset, actions: actions)
                .id(day)                                         // a new day is a new page: fresh queries, nothing carried over
                .navigationDestination(for: MB4Route.self) { destination($0).pushedInStack() }
        }
        .fullScreenCover(item: $scan) { ScannerView(mode: $0.mode, meal: $0.meal, day: $0.day) }
        .onAppear { checkStale() }
        .onDisappear { touch() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkStale() } else { touch() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in checkStale() }
        .onChange(of: day) { _, d in router.logDay = d }
    }

    private var actions: MB4Actions {
        MB4Actions(
            touch: touch,
            prepareToLog: { checkStale() },
            step: step,
            goToday: { reset = nil; day = Calendar.current.startOfDay(for: .now); touch() },
            dismissReset: { withAnimation(Theme.Motion.snappy) { reset = nil } },
            undoReset: { if let r = reset { reset = nil; day = r.from; touch() } },
            open: { touch(); path.append($0) },
            scan: { mode in let d = checkStale(); scan = MB4Scan(mode: mode, meal: meal, day: d) },
            moreWays: { let d = checkStale(); router.logDay = d; router.presentAdd(meal: meal) }
        )
    }

    @ViewBuilder private func destination(_ route: MB4Route) -> some View {
        switch route {
        case .detail(let target): FoodDetailView(target: target)
        case .quick(let meal, let day): QuickAddSheet(meal: meal, day: day)
        case .quickEdit(let entry): QuickAddSheet(meal: entry.meal, day: entry.day, editing: entry)
        case .newFood(let meal, let day): CustomFoodForm(prefill: nil, meal: meal, day: day)
        }
    }

    private func touch() { lastActive = .now }

    /// Moves the log to today when it went stale, and returns the day a new entry should land on.
    @discardableResult private func checkStale(now: Date = .now) -> Date {
        let r = StaleDayGuard.dayToShow(shown: day, lastActive: lastActive, now: now)
        if StaleDayGuard.resetReason(lastActive: lastActive, now: now) != nil {
            meal = FoodRepository.defaultMeal(at: now)          // a fresh session picks the meal for the time of day
        }
        if r.day != day {
            withAnimation(Theme.Motion.snappy) {
                if let reason = r.reason, reason != .firstOpen { reset = MB4Reset(from: day, reason: reason) }
                day = r.day
            }
            router.logDay = r.day
        }
        lastActive = now
        return r.day
    }

    private func step(_ delta: Int) {
        let cal = Calendar.current
        guard let d = cal.date(byAdding: .day, value: delta, to: day) else { return }
        day = min(cal.startOfDay(for: d), cal.startOfDay(for: .now))         // no logging into the future
        reset = nil
        touch()
    }
}

/// Where the page can take you; every screen is pushed, never stacked as a popup.
enum MB4Route: Hashable {
    case detail(FoodDetailTarget)
    case quick(Meal, Date)
    case quickEdit(LogEntry)
    case newFood(Meal, Date)
}

/// The log jumped back to today on its own; the page says so inline and offers the way back.
struct MB4Reset: Equatable {
    var from: Date
    var reason: StaleDayGuard.Reason
}

struct MB4Scan: Identifiable {
    let id = UUID()
    let mode: ScanMode
    let meal: Meal
    let day: Date
}

/// What the page asks of the screen that owns the day.
struct MB4Actions {
    /// Any interaction: restarts the 30-minute clock.
    var touch: () -> Void
    /// Call right before logging: reloads to today if the log went stale, and returns the day to log on.
    var prepareToLog: () -> Date
    var step: (Int) -> Void
    var goToday: () -> Void
    var dismissReset: () -> Void
    var undoReset: () -> Void
    var open: (MB4Route) -> Void
    var scan: (ScanMode) -> Void
    var moreWays: () -> Void
}

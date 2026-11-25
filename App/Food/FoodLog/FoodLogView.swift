import SwiftUI
import Combine
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic
import HealthDesign

/// The Food tab: what's left of today's budget up top, foods that fit it one tap away, then the day as a time-stamped feed.
///
/// Budget and "fits your budget" come from food log design 4, the feed from design 1. Nothing asks "are you sure": every add and every
/// delete shows an Undo bar at the bottom instead. Every screen it opens is pushed, never stacked as a popup.
///
/// The day lives on `AppRouter.logDay` (Add Food, the scanner and Search all log to it). `LogDaySession` decides when it has gone stale:
/// 30 minutes without using the log, or a new calendar day, sends it back to today before anything is logged.
struct FoodLogView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @State private var session = LogDaySession()
    @State private var reset: FoodLogReset?
    /// The meal picked on the page; nil means the one the time of day suggests.
    @State private var mealOverride: Meal?
    /// Goes up when a stale log starts over, so the page can clear a half-typed search.
    @State private var freshCount = 0
    @State private var path = NavigationPath()
    @State private var scan: FoodLogScan?
    @State private var copy: CopyRequest?

    private var calendar: Calendar { .current }
    private var isToday: Bool { calendar.isDateInToday(router.logDay) }

    var body: some View {
        NavigationStack(path: $path) {
            FoodLogPage(day: router.logDay, mealOverride: $mealOverride, reset: reset, freshCount: freshCount, actions: actions)
                .id(router.logDay)                                   // a new day is a new page: fresh queries, nothing carried over
                .navigationTitle("Food")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(for: FoodLogRoute.self) { destination($0).pushedInStack() }
        }
        .fullScreenCover(item: $scan) { ScannerView(mode: $0.mode, meal: $0.meal, day: $0.day) }
        .sheet(item: $copy) { CopySheet(request: $0, destination: router.logDay).tallSheet() }
        .onAppear { check() }
        .onDisappear { touch() }                                     // leaving the log is the last time it was used
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { check() } else if router.tab == .food { touch() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in check(use: false) }
        .task {
            // catches 30 idle minutes while the log just sits on screen
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                check(use: false)
            }
        }
    }

    // MARK: toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: Theme.Spacing.xxs) {
                Button { shift(-1) } label: { dayArrow("chevron.left") }
                    .accessibilityLabel("Previous Day")
                Button { if !isToday { goToday() } } label: {
                    Text(FoodLogDay.title(router.logDay))
                        .font(Theme.Typography.cardTitle)
                        .contentTransition(.numericText())
                        .frame(minWidth: 104)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint(isToday ? "" : "Goes back to today")
                Button { shift(1) } label: { dayArrow("chevron.right") }
                    .disabled(isToday)
                    .accessibilityLabel("Next Day")
            }
            .tint(.primary)
        }
        ToolbarItem(placement: .topBarLeading) { moreMenu.tint(.primary) }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Log", systemImage: "plus") { moreWays() }
                .primaryToolbarAction()
        }
    }

    private func dayArrow(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.body.weight(.semibold))
            .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight)
            .contentShape(Rectangle())
    }

    private var moreMenu: some View {
        Menu {
            if !isToday { Button("Go to Today", systemImage: "calendar.circle") { goToday() } }
            Button("Copy Yesterday", systemImage: "arrow.uturn.backward") { copyDay(-1) }
            Button("Copy Same Day Last Week", systemImage: "calendar") { copyDay(-7) }
            Button("Copy From a Day…", systemImage: "calendar.badge.clock") { touch(); copy = CopyRequest(kind: .day) }
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .accessibilityLabel("Copy a previous day")
    }

    // MARK: what the page asks for

    private var actions: FoodLogActions {
        FoodLogActions(
            touch: touch,
            prepareToLog: { check() },
            dismissReset: { withAnimation(Theme.Motion.snappy) { reset = nil } },
            undoReset: {
                guard let r = reset else { return }
                reset = nil
                router.logDay = r.from
                touch()
            },
            open: { touch(); path.append($0) },
            scan: { mode, meal in let d = check(); scan = FoodLogScan(mode: mode, meal: meal, day: d) },
            moreWays: moreWays,
            copyMeal: { meal, entries in touch(); copy = CopyRequest(kind: .meal(meal, entries)) }
        )
    }

    @ViewBuilder private func destination(_ route: FoodLogRoute) -> some View {
        switch route {
        case .detail(let target): FoodDetailView(target: target)
        case .quick(let meal, let day): QuickAddSheet(meal: meal, day: day)
        case .quickEdit(let entry): QuickAddSheet(meal: entry.meal, day: entry.day, editing: entry)
        case .newFood(let meal, let day): CustomFoodForm(prefill: nil, meal: meal, day: day)
        }
    }

    // MARK: day

    private func touch() { session.touch(day: router.logDay, now: .now) }

    /// Moves the log to today when it went stale, and returns the day a new entry should land on.
    @discardableResult private func check(use: Bool = true) -> Date {
        let shownBefore = router.logDay
        let c = session.check(day: shownBefore, now: .now, use: use)
        if c.fresh {
            mealOverride = nil                                       // a fresh session picks the meal for the time of day
            freshCount += 1
        }
        if c.day != calendar.startOfDay(for: shownBefore) {
            withAnimation(Theme.Motion.snappy) {
                if let reason = c.jumped, reason != .firstOpen { reset = FoodLogReset(from: shownBefore, reason: reason) }
                router.logDay = c.day
            }
        }
        return c.day
    }

    private func shift(_ days: Int) {
        guard let d = calendar.date(byAdding: .day, value: days, to: router.logDay) else { return }
        let next = min(calendar.startOfDay(for: d), calendar.startOfDay(for: .now))     // no logging into the future
        withAnimation(Theme.Motion.snappy) { router.logDay = next; reset = nil }
        touch()
    }

    private func goToday() {
        withAnimation(Theme.Motion.snappy) { router.logDay = calendar.startOfDay(for: .now); reset = nil }
        touch()
    }

    private func moreWays() {
        let d = check()
        router.presentAdd(meal: mealOverride ?? FoodLogMeal.suggested(for: d))
    }

    private func copyDay(_ offset: Int) {
        let d = check()
        guard let source = calendar.date(byAdding: .day, value: offset, to: d) else { return }
        let from = calendar.startOfDay(for: source)
        let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == from }))) ?? []
        FoodRepository.copy(entries, to: d, context: context)
    }
}

/// Where the page can take you; every screen is pushed.
enum FoodLogRoute: Hashable {
    case detail(FoodDetailTarget)
    case quick(Meal, Date)
    case quickEdit(LogEntry)
    case newFood(Meal, Date)
}

/// The log moved itself back to today; the page says so inline and offers the way back.
struct FoodLogReset: Equatable {
    var from: Date
    var reason: StaleDayGuard.Reason
}

struct FoodLogScan: Identifiable {
    let id = UUID()
    let mode: ScanMode
    let meal: Meal
    let day: Date
}

/// What the page asks of the screen that owns the day.
struct FoodLogActions {
    /// Any interaction: restarts the 30-minute clock.
    var touch: () -> Void
    /// Call right before logging: moves to today if the log went stale, and returns the day to log on.
    var prepareToLog: () -> Date
    var dismissReset: () -> Void
    var undoReset: () -> Void
    var open: (FoodLogRoute) -> Void
    var scan: (ScanMode, Meal) -> Void
    var moreWays: () -> Void
    var copyMeal: (Meal, [LogEntry]) -> Void
}

enum FoodLogDay {
    static func title(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

@MainActor enum FoodLogMeal {
    /// The meal a new entry goes to when none is picked: the time of day on today, else dinner-ish for a past day's catch-up.
    static func suggested(for day: Date, lastLogged: Meal? = nil, calendar: Calendar = .current) -> Meal {
        if calendar.isDateInToday(day) { return FoodRepository.defaultMeal() }
        return lastLogged ?? .snacks
    }
}

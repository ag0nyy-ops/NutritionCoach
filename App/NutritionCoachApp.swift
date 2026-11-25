import SwiftUI
import SwiftData
import NutritionModels
import HealthDesign

@main
struct NutritionCoachApp: App {
    private let container: ModelContainer?
    private let loadError: String?

    init() {
        do { container = try SharedStore.makeContainer(); loadError = nil }
        catch { container = nil; loadError = error.localizedDescription }
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                #if DEBUG
                if DebugLaunch.flag("widgetGallery") { NavigationStack { WidgetGallery() }.modelContainer(container) } else { RootView().modelContainer(container) }
                #else
                RootView().modelContainer(container)
                #endif
            } else {
                ContentUnavailableView("Couldn't open your data", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(loadError ?? ""))
            }
        }
    }
}

enum AppTab: Hashable { case summary, food, plan, search }

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var router = { let r = AppRouter(); r.tab = DebugLaunch.tab ?? .summary; return r }()
    #else
    @State private var router = AppRouter()
    #endif

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Summary", systemImage: "square.grid.2x2", value: AppTab.summary) { SummaryView() }
            Tab("Food", systemImage: "fork.knife", value: AppTab.food) { FoodLogCompare() }      // swipe between the 5 food log designs; the old page is still in App/Food
            Tab("Plan", systemImage: "list.bullet.clipboard", value: AppTab.plan) { StrategyView() }
            // A plain tab with an always-visible search field. On iOS 27.3 (tested on the phone) `Tab(role: .search)` drew neither the detached
            // search bubble nor a field, so the field itself could not be found; this form shows it everywhere.
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) { GlobalSearchView() }
        }
        .healthAccent(.nutrition)
        .sensoryFeedback(.selection, trigger: router.tab)
        .environment(router)
        .sheet(isPresented: $router.showAddFood) { AddFoodView().environment(router).tallSheet() }
        #if DEBUG
        .onAppear { if DebugLaunch.flag("openAddFood") { router.presentAdd() }; DebugLaunch.applyPrefs(); DemoSeed.runIfRequested(context); DemoSeed.seedFoodIfRequested(context); DemoSeed.seedExpenditureIfRequested(context); DemoSeed.seedStrategyIfRequested(context); DebugLaunch.applyGoal(context) }
        #endif
        .task(id: scenePhase) {
            if scenePhase == .background { WidgetSnapshotWriter.write(context: context); router.touchLogDay() }
            if scenePhase == .active {
                router.freshLogDay()                     // back after 30 idle minutes or on a new day: every add path logs into today
                #if DEBUG
                print("accessibility: reduceMotion=\(UIAccessibility.isReduceMotionEnabled) reduceTransparency=\(UIAccessibility.isReduceTransparencyEnabled)")      // for checking the simulator settings took
                #endif
                FoodSearchHub.shared.warmUp()                    // opens the food index off the main thread (first launch loads the bundled foods)
                await HealthSync.run(context: context)
                await PhaseSync.run(context: context)
            }
        }
    }
}

/// Honest placeholder for tabs whose feature lands in a later phase.
struct ComingSoon: View {
    let title: String, symbol: String, phase: Int
    var searchable = false
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: symbol,
                                   description: Text("Arrives in Phase \(phase)."))
                .navigationTitle(title)
                .if(searchable) { $0.searchable(text: $query) }
        }
    }
}

extension View {
    @ViewBuilder func `if`<T: View>(_ condition: Bool, transform: (Self) -> T) -> some View {
        if condition { transform(self) } else { self }
    }
}

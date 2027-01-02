import SwiftUI
import SwiftData
import NutritionModels
import HealthDesign

@main
struct NutritionCoachApp: App {
    private let watchLink: Void = PhoneWatchLink.shared.activate()
    @UIApplicationDelegateAdaptor(PhotoAppDelegate.self) private var photoDelegate
    private let container: ModelContainer?
    private let loadError: String?

    init() {
        switch AppData.container {
        case .success(let c): container = c; loadError = nil
        case .failure(let e): container = nil; loadError = e.localizedDescription
        }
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

enum AppTab: Hashable { case summary, food, plan, knowledge }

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
            Tab("Food", systemImage: "fork.knife", value: AppTab.food) { FoodLogView() }
            Tab("Plan", systemImage: "list.bullet.clipboard", value: AppTab.plan) { StrategyView() }
            Tab("Knowledge", systemImage: "book", value: AppTab.knowledge) { KnowledgeView() }
            // No Search tab: finding a food lives in Add Food (the + / Log buttons), where you'd log it anyway.
        }
        .healthAccent(.nutrition)
        #if DEBUG
        .modifier(DebugDisplayOverrides())
        #endif
        .macSync()                                              // pairs with Nutrition on the Mac (Settings > Mac)
        .sensoryFeedback(.selection, trigger: router.tab)
        .environment(router)
        .photoInbox(router)
        .sheet(isPresented: $router.showAddFood) { AddFoodView().environment(router).tallSheet() }
        .sheet(isPresented: $router.showAddWeight) { AddWeightSheet().shortSheet() }
        .onReceive(NotificationCenter.default.publisher(for: PendingAction.requested)) { _ in openPending() }      // a Shortcut run while the app is open
        #if DEBUG
        .onAppear { if DebugLaunch.flag("openAddFood") { router.presentAdd() }; DebugLaunch.applyPrefs(); DemoSeed.runIfRequested(context); DemoSeed.seedFoodIfRequested(context); DemoSeed.seedExpenditureIfRequested(context); DemoSeed.seedStrategyIfRequested(context); DebugLaunch.applyGoal(context) }
        #endif
        .task(id: scenePhase) {
            if scenePhase == .background { WidgetSnapshotWriter.write(context: context) }
            if scenePhase == .active {
                openPending()
                #if DEBUG
                print("accessibility: reduceMotion=\(UIAccessibility.isReduceMotionEnabled) reduceTransparency=\(UIAccessibility.isReduceTransparencyEnabled)")      // for checking the simulator settings took
                #endif
                FoodSearchHub.shared.warmUp()                    // opens the food index off the main thread (first launch loads the bundled foods)
                await HealthSync.run(context: context)
                await PhaseSync.run(context: context)
            }
        }
    }

    /// A Shortcut, control or widget button asked for a screen (see `PendingAction`): show it once.
    private func openPending() {
        guard let a = PendingAction.take() else { return }
        switch a {
        case .addFood: router.showAddWeight = false; router.presentAdd()
        case .addWeight: router.showAddFood = false; router.showAddWeight = true
        }
    }
}

#if DEBUG
/// Simulator-only stand-ins for iPhone display settings that `simctl` can't switch, for the display-settings tests and screenshots:
/// `-forceBoldText YES` (Settings > Display & Text Size > Bold Text), `-forceWidth 320` (Display Zoom: a 6.1" iPhone zoomed is 320 pt wide,
/// a Pro Max zoomed 375), `-forceAppearance dark|light`. Text size comes from `-UIPreferredContentSizeCategoryName`; Increase Contrast,
/// Reduce Transparency and Reduce Motion are switched on the simulator itself (see `tools/display-matrix.sh`).
struct DebugDisplayOverrides: ViewModifier {
    func body(content: Content) -> some View {
        let d = UserDefaults.standard
        let width = d.string(forKey: "forceWidth").flatMap(Double.init).map { CGFloat($0) }
        let scheme: ColorScheme? = switch d.string(forKey: "forceAppearance") { case "dark": .dark; case "light": .light; default: nil }
        content
            .if(d.bool(forKey: "forceBoldText")) { $0.environment(\.legibilityWeight, .bold) }
            .preferredColorScheme(scheme)
            .if(width != nil) { $0.frame(width: width).frame(maxWidth: .infinity).background(Color.black.ignoresSafeArea()) }
    }
}
#endif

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

import SwiftUI
import SwiftData
import PeerSync
import NutritionCore
import NutritionModels
import HealthDesign

/// Nutrition on the Mac: log food (search, quick add, the camera scanner) and weigh-ins, synced with the iPhone app over the home Wi-Fi.
/// It keeps its own copy of the data (no App Group on a free team) and has no Apple Health; the iPhone writes to Health for it.
@main
struct NutritionMacApp: App {
    private let container: ModelContainer?
    private let loadError: String?

    init() {
        do { container = try SharedStore.makeContainer(); loadError = nil }
        catch { container = nil; loadError = error.localizedDescription }
        FoodSearchHub.shared.warmUp()
    }

    var body: some Scene {
        WindowGroup("Nutrition") {
            if let container {
                MacRootView()
                    .modelContainer(container)
                    .frame(minWidth: 820, minHeight: 560)
            } else {
                ContentUnavailableView("Couldn't open your data", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(loadError ?? ""))
            }
        }
        .windowToolbarStyle(.unified)
    }
}

enum MacSection: String, CaseIterable, Identifiable, Hashable {
    case today = "Today", add = "Add Food", scan = "Scan", quick = "Quick Add", weight = "Weight", sync = "iPhone Sync"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .today: "fork.knife"
        case .add: "magnifyingglass"
        case .scan: "barcode.viewfinder"
        case .quick: "bolt"
        case .weight: "scalemass"
        case .sync: "iphone.and.arrow.forward"
        }
    }
}

/// The selected day and meal, shared by every screen that logs.
@MainActor @Observable final class MacLogState {
    var day = Calendar.current.startOfDay(for: .now)
    var meal = FoodRepository.defaultMeal()
    func show(_ d: Date) { day = Calendar.current.startOfDay(for: d) }
}

struct MacRootView: View {
    @Environment(\.modelContext) private var context
    @State private var section: MacSection? = .today
    @State private var state = MacLogState()
    @State private var sync: SyncCoordinator?

    var body: some View {
        NavigationSplitView {
            List(MacSection.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.symbol).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) {
                if let sync { SyncBadge(sync: sync).padding(10) }
            }
        } detail: {
            Group {
                switch section ?? .today {
                case .today: TodayView()
                case .add: MacAddFoodView()
                case .scan: MacScannerView()
                case .quick: MacQuickAddView()
                case .weight: MacWeightView()
                case .sync: if let sync { MacSyncView(sync: sync) }
                }
            }
            .environment(state)
        }
        .healthAccent(.nutrition)
        .onAppear(perform: startSync)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in sync?.localChanged() }
    }

    private func startSync() {
        guard sync == nil else { return }
        let c = SyncCoordinator(role: .client, config: NutritionSyncConfig.config, store: NutritionSyncStore(context: context))
        sync = c
        c.start()
        if !c.isPaired { section = .sync }
    }
}

/// The small line at the bottom of the sidebar.
struct SyncBadge: View {
    let sync: SyncCoordinator
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer(minLength: 0)
        }
    }
    private var color: Color {
        switch sync.status {
        case .synced: .green
        case .syncing, .connecting: .orange
        case .failed: .red
        default: .gray
        }
    }
    private var line: String {
        if case .synced = sync.status, let last = sync.lastSync {
            return "Synced with \(sync.peerName ?? "iPhone") \(last.formatted(.relative(presentation: .named)))"
        }
        if sync.status == .waiting { return "Open Nutrition on your iPhone to sync" }
        return sync.status.text
    }
}

/// Meal names follow the iPhone's (Settings there can rename them; the names sync).
enum MealNames {
    static func name(_ m: Meal) -> String {
        if let json = SharedStore.defaults.string(forKey: SettingsKey.mealNames), let data = json.data(using: .utf8),
           let names = try? JSONDecoder().decode([String: String].self, from: data), let n = names[m.rawValue], !n.isEmpty { return n }
        return m.rawValue.capitalized
    }
}

enum Fmt {
    static func int(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0))) }
    static func one(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }
    static func macros(_ n: Nutrition) -> String { "P \(int(n.protein)) · C \(int(n.carbs)) · F \(int(n.fat))" }
}

import SwiftUI
import SwiftData
import PeerSync
import NutritionModels

/// The iPhone side of Mac sync. The app is the host: while it's open it lets a paired Mac connect over the home Wi-Fi, and the Mac
/// drives each sync. Entries that arrive from the Mac are written to Apple Health here (the Mac has no Health).
@MainActor
enum MacSync {
    private(set) static var shared: SyncCoordinator?

    static func coordinator(context: ModelContext) -> SyncCoordinator {
        if let shared { return shared }
        let store = NutritionSyncStore(context: context, hooks: healthHooks) {
            Task { await AppRefresh.weightsChanged(context) }       // widgets and reminders follow synced weigh-ins
        }
        let c = SyncCoordinator(role: .host, config: NutritionSyncConfig.config, store: store)
        shared = c
        return c
    }

    /// Same rules as logging on the iPhone: food the Mac logged goes to Health, deletes take the Health copy with them, a weigh-in typed
    /// on the Mac is saved to Health once and gets its sample id (which then syncs back).
    private static var healthHooks: NutritionSync.Hooks {
        NutritionSync.Hooks(
            logSaved: { FoodRepository.syncToHealth($0) },
            logRemoving: { FoodRepository.removeFromHealth($0) },
            weightSaved: { e in
                guard e.healthKitUUID == nil, e.source == "manual", SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled) else { return }
                let kg = e.kg, date = e.date
                Task { @MainActor in
                    guard let uuid = try? await HealthWeightStore().save(kg: kg, date: date) else { return }
                    e.healthKitUUID = uuid
                    try? e.modelContext?.save()
                }
            },
            weightRemoving: { e in
                guard let id = e.healthKitUUID, SharedStore.defaults.bool(forKey: SettingsKey.healthEnabled) else { return }
                Task { try? await HealthWeightStore().delete(uuid: id) }
            })
    }
}

/// Opens sync while the app is in front, closes it in the background, and tells the Mac when something was saved.
struct MacSyncModifier: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: scenePhase, initial: true) { _, phase in
                let sync = MacSync.coordinator(context: context)
                switch phase {
                case .active: sync.start()
                case .background: sync.stop()
                default: break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in MacSync.shared?.localChanged() }
    }
}

extension View {
    func macSync() -> some View { modifier(MacSyncModifier()) }
}

/// Settings > Mac: pair a Mac and see when it last synced.
struct MacSyncView: View {
    @Environment(\.modelContext) private var context
    @State private var sync: SyncCoordinator?

    var body: some View {
        Form {
            if let sync {
                Section {
                    LabeledContent("Status", value: sync.status.text)
                    if let name = sync.peerName, sync.isPaired { LabeledContent("Mac", value: name) }
                    if let last = sync.lastSync { LabeledContent("Last sync") { Text("\(last, style: .relative) ago") } }
                } footer: {
                    Text("Your Mac syncs with this iPhone over the same Wi-Fi while Nutrition is open here. Food logged on the Mac goes to Apple Health from this iPhone.")
                }

                Section {
                    if let code = sync.pairingCode {
                        VStack(spacing: 8) {
                            Text("Type this code in Nutrition on your Mac")
                                .font(.subheadline).foregroundStyle(.secondary)
                            Text("\(code.prefix(3)) \(code.suffix(3))")
                                .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                                .accessibilityLabel(code.map(String.init).joined(separator: " "))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        Button("Cancel Pairing", role: .cancel) { sync.endPairing() }
                    } else {
                        Button(sync.isPaired ? "Pair a Different Mac" : "Pair a Mac") { sync.beginPairing() }
                    }
                    if sync.isPaired {
                        Button("Forget This Mac", role: .destructive) { sync.unpair(); sync.start() }
                    }
                } footer: {
                    if sync.pairingCode != nil { Text("Keep this screen open until the Mac says it's paired.") }
                }
            }
        }
        .navigationTitle("Mac")
        .onAppear { sync = MacSync.coordinator(context: context) }
        .onDisappear { sync?.endPairing() }
    }
}

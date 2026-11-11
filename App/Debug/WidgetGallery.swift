#if DEBUG
import SwiftUI
import SwiftData
import WidgetKit
import NutritionCore
import NutritionModels

/// Debug only (`-widgetGallery YES`, or Settings > Debug > Widget Gallery): every widget view at real widget sizes. "Real" writes a snapshot from the
/// current data (the same one the widgets read); "Sample" uses made-up numbers. These are the real widget views, not the system's rendering, so how
/// they sit on the Home Screen, Lock Screen and in tinted mode is only checked by adding the widgets.
struct WidgetGallery: View {
    @Environment(\.modelContext) private var context
    @State private var real = true
    @State private var snap = WidgetSnapshot.sample
    @State private var trend = TrendLoader.load(snapshot: .sample)
    @State private var body_ = BodyMetricChoice.bodyFat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Data", selection: $real) { Text("Real").tag(true); Text("Sample").tag(false) }.pickerStyle(.segmented)
                Picker("Body widget", selection: $body_) { Text("Body Fat").tag(BodyMetricChoice.bodyFat); Text("Lean Mass").tag(BodyMetricChoice.leanMass) }.pickerStyle(.segmented)
                group("Calories & Macros", [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular]) { RingsWidgetView(snap: snap, familyOverride: $0) }
                group("Trend Weight", [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline]) { TrendWidgetView(entry: trend, familyOverride: $0) }
                group("Energy Balance", [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline]) { ExpenditureWidgetView(snap: snap, familyOverride: $0) }
                group("Body Composition", [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline]) { BodyWidgetView(snap: snap, metric: body_, familyOverride: $0) }
                group("Weight & Body", [.systemMedium, .systemLarge]) { WeightAndBodyWidgetView(snap: snap, familyOverride: $0) }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Widget Gallery").navigationBarTitleDisplayMode(.inline)
        .onAppear { DebugLaunch.applyPrefs(); DemoSeed.runIfRequested(context); DemoSeed.seedFoodIfRequested(context); DebugLaunch.applyGoal(context); reload() }
        .onChange(of: real) { _, _ in reload() }
    }

    private func reload() {
        if real { WidgetSnapshotWriter.write(context: context); snap = WidgetSnapshotStore.load() ?? .sample } else { snap = .sample }
        trend = TrendLoader.load(snapshot: snap)
    }

    private func size(_ f: WidgetFamily) -> (CGFloat, CGFloat, Bool) {
        switch f {
        case .systemSmall: (158, 158, true); case .systemMedium: (338, 158, true); case .systemLarge: (338, 354, true)
        case .accessoryRectangular: (172, 76, false); case .accessoryCircular: (76, 76, false); default: (220, 26, false)
        }
    }

    private func group<V: View>(_ title: String, _ families: [WidgetFamily], @ViewBuilder _ view: @escaping (WidgetFamily) -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ForEach(families, id: \.self) { f in
                let (w, h, home) = size(f)
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(describing: f)).font(.caption2).foregroundStyle(.secondary)
                    view(f).padding(home ? 16 : 8).frame(width: w, height: h)
                        .background(home ? Color(.systemBackground) : Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: home ? 22 : 14))
                        .environment(\.colorScheme, home ? .light : .dark)
                }
            }
        }
    }
}
#endif

#if DEBUG
import SwiftUI
import SwiftData
import WidgetKit

/// Simulator-only (`-widgetGallery YES`): the real widget views at real widget sizes, fed by the real loader.
struct WidgetGallery: View {
    @Environment(\.modelContext) private var context
    @State private var entry = TrendLoader.load()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                cell("systemSmall", .systemSmall, 158, 158, home: true)
                cell("systemMedium", .systemMedium, 338, 158, home: true)
                cell("accessoryRectangular", .accessoryRectangular, 172, 76, home: false)
                HStack(spacing: 14) {
                    cell("accessoryCircular", .accessoryCircular, 76, 76, home: false)
                    cell("accessoryInline", .accessoryInline, 220, 26, home: false)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .onAppear { DebugLaunch.applyPrefs(); DemoSeed.runIfRequested(context); DebugLaunch.applyGoal(context); entry = TrendLoader.load() }
    }

    private func cell(_ name: String, _ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, home: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            TrendWidgetView(entry: entry, familyOverride: family)
                .padding(home ? 16 : 8)
                .frame(width: w, height: h)
                .background(home ? Color(.systemBackground) : Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: home ? 22 : 14))
                .environment(\.colorScheme, home ? .light : .dark)
        }
    }
}
#endif

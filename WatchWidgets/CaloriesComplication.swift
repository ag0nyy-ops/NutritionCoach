import SwiftUI
import WidgetKit
import NutritionShared

struct CaloriesEntry: TimelineEntry {
    let date: Date
    let left: Double?
    let fraction: Double
}

struct CaloriesProvider: TimelineProvider {
    private func entry(_ date: Date, _ snapshot: WidgetSnapshot?) -> CaloriesEntry {
        guard let s = snapshot?.asOf(date), let target = s.targetKcal, target > 0 else { return CaloriesEntry(date: date, left: nil, fraction: 0) }
        return CaloriesEntry(date: date, left: target - s.eatenKcal, fraction: min(1, max(0, s.eatenKcal / target)))
    }
    func placeholder(in context: Context) -> CaloriesEntry { entry(.now, .sample) }
    func getSnapshot(in context: Context, completion: @escaping (CaloriesEntry) -> Void) {
        completion(entry(.now, context.isPreview ? .sample : WidgetSnapshotStore.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CaloriesEntry>) -> Void) {
        let s = WidgetSnapshotStore.load(), now = Date.now
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(24 * 3600))
        completion(Timeline(entries: [entry(now, s), entry(midnight, s)], policy: .atEnd))
    }
}

struct CaloriesComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CaloriesEntry
    private var number: String { entry.left.map { "\(Int(abs($0).rounded()))" } ?? "–" }
    private var word: String { (entry.left ?? 0) < 0 ? "over" : "left" }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: Label("\(number) kcal \(word)", systemImage: "fork.knife")
            case .accessoryCorner: Image(systemName: "fork.knife").font(.title3).widgetLabel("\(number) \(word)")
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Label("\(number) kcal \(word)", systemImage: "fork.knife").font(.headline)
                    ProgressView(value: entry.fraction)
                }
            default:
                Gauge(value: entry.fraction) { Image(systemName: "fork.knife") } currentValueLabel: { Text(number).minimumScaleFactor(0.5) }
                    .gaugeStyle(.accessoryCircular)
            }
        }
        .containerBackground(.clear, for: .widget)
    }
}

@main
struct CaloriesComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NutritionCalories", provider: CaloriesProvider()) { CaloriesComplicationView(entry: $0) }
            .configurationDisplayName("Calories Left")
            .description("Calories left of today's target.")
            .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

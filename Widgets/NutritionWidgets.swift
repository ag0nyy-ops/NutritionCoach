import SwiftUI
import WidgetKit
import NutritionCore
import NutritionModels

struct TrendProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrendEntry {
        // Shape only: WidgetKit shows this redacted while the real data loads.
        let pts = (0..<30).map { TrendPoint(day: .now.addingTimeInterval(Double($0 - 29) * 86400), scaleKg: nil, trendKg: 80 - Double($0) * 0.02) }
        return TrendEntry(date: .now, unit: TrendSettings.unit, points: pts, rateKg: -0.2, lastWeighIn: .now)
    }
    func getSnapshot(in context: Context, completion: @escaping @Sendable (TrendEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : TrendLoader.load())
    }
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TrendEntry>) -> Void) {
        // The app reloads timelines whenever weigh-ins or trend settings change; this hourly refresh is the backstop.
        completion(Timeline(entries: [TrendLoader.load()], policy: .after(.now.addingTimeInterval(3600))))
    }
}

struct TrendWeightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TrendWeight", provider: TrendProvider()) { entry in
            TrendWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Trend Weight")
        .description("Your smoothed weight and weekly rate.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

@main struct NutritionWidgetBundle: WidgetBundle {
    var body: some Widget { TrendWeightWidget() }
}

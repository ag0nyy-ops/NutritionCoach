import SwiftUI
import WidgetKit
import AppIntents
import NutritionCore
import NutritionModels

// One widget kind per Summary card, each with the families that make sense for it. Data comes from the snapshot the app writes
// (WidgetSnapshotStore); the extension never queries HealthKit or the database. The Activity rings card has no widget: its ring view is
// UIKit (HKActivityRingView) and cannot render in a widget, and a lookalike would be a fake, so there isn't one.

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snap: .sample) }
    func getSnapshot(in context: Context, completion: @escaping @Sendable (SnapshotEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : SnapshotEntry(date: .now, snap: WidgetSnapshotStore.load()))
    }
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<SnapshotEntry>) -> Void) {
        // The app reloads timelines whenever food, weigh-ins or targets change; this hourly refresh is the backstop.
        completion(Timeline(entries: SnapshotEntry.todayAndMidnight(WidgetSnapshotStore.load()), policy: .after(.now.addingTimeInterval(3600))))
    }
}

extension SnapshotEntry {
    /// Now, plus an entry at midnight with the eaten totals cleared, so a widget doesn't show yesterday's food until the app next runs.
    static func todayAndMidnight(_ snap: WidgetSnapshot?, now: Date = .now) -> [SnapshotEntry] {
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        return [SnapshotEntry(date: now, snap: snap?.asOf(now)), SnapshotEntry(date: midnight, snap: snap?.asOf(midnight))]
    }
}

struct TrendProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrendEntry { TrendLoader.load(snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping @Sendable (TrendEntry) -> Void) { completion(context.isPreview ? placeholder(in: context) : TrendLoader.load()) }
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TrendEntry>) -> Void) {
        completion(Timeline(entries: [TrendLoader.load()], policy: .after(.now.addingTimeInterval(3600))))
    }
}

struct BodyIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Body Composition"
    static let description = IntentDescription("Body fat or lean mass.")
    @Parameter(title: "Metric", default: .bodyFat) var metric: BodyMetricChoice
}

struct BodyProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snap: .sample) }
    func snapshot(for configuration: BodyIntent, in context: Context) async -> SnapshotEntry {
        SnapshotEntry(date: .now, snap: context.isPreview ? .sample : WidgetSnapshotStore.load(), body: configuration.metric)
    }
    func timeline(for configuration: BodyIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        Timeline(entries: [SnapshotEntry(date: .now, snap: WidgetSnapshotStore.load(), body: configuration.metric)], policy: .after(.now.addingTimeInterval(3600)))
    }
}

struct RingsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.rings, provider: SnapshotProvider()) { entry in
            RingsWidgetView(snap: entry.snap).containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Calories & Macros")
        .description("Today's calories and macros as rings, with what's left.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct TrendWeightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.trendWeight, provider: TrendProvider()) { entry in
            TrendWidgetView(entry: entry).containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Trend Weight")
        .description("Your smoothed weight and weekly rate.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct ExpenditureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.expenditure, provider: SnapshotProvider()) { entry in
            ExpenditureWidgetView(snap: entry.snap).containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Energy Balance")
        .description("Your expenditure estimate and today's balance.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct BodyCompositionWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.bodyComposition, intent: BodyIntent.self, provider: BodyProvider()) { entry in
            BodyWidgetView(snap: entry.snap, metric: entry.body).containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Body Composition")
        .description("Body fat or lean mass: choose which when you edit the widget.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct WeightAndBodyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.weightAndBody, provider: SnapshotProvider()) { entry in
            WeightAndBodyWidgetView(snap: entry.snap).containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Weight & Body")
        .description("Trend weight, body fat and lean mass together.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct QuickLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.quickLog, provider: SnapshotProvider()) { entry in
            QuickLogWidgetView(snap: entry.snap).containerBackground(for: .widget) { Color(.systemBackground) }
        }
        .configurationDisplayName("Quick Log")
        .description("Calories left today, with buttons to log food or your weight.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main struct NutritionWidgetBundle: WidgetBundle {
    var body: some Widget {
        // Home Screen widgets are left out on purpose (RingsWidget, TrendWeightWidget, ExpenditureWidget, BodyCompositionWidget,
        // WeightAndBodyWidget, QuickLogWidget): controls only.
        LogFoodControl()
        LogWeightControl()
        CaloriesLeftControl()
    }
}

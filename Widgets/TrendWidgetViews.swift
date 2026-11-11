import SwiftUI
import WidgetKit
import SwiftData
import NutritionCore
import NutritionModels

/// What a trend-weight widget shows. Built by the timeline provider (and by the in-app DEBUG gallery).
struct TrendEntry: TimelineEntry, Sendable {
    var date: Date
    var unit: WeightUnit
    var points: [TrendPoint]          // last ~30 days of trend
    var rateKg: Double?
    var lastWeighIn: Date?
    var latest: TrendPoint? { points.last }
}

enum TrendLoader {
    /// Reads the snapshot the app wrote into the App Group container (no database, no HealthKit in the extension).
    static func load(now: Date = .now, snapshot: WidgetSnapshot? = WidgetSnapshotStore.load()) -> TrendEntry {
        guard let s = snapshot else { return TrendEntry(date: now, unit: TrendSettings.unit, points: [], rateKg: nil, lastWeighIn: nil) }
        let n = s.weightSeriesKg.count
        let pts = s.weightSeriesKg.enumerated().map { i, kg in TrendPoint(day: now.addingTimeInterval(-Double(n - 1 - i) * 86400), scaleKg: nil, trendKg: kg) }
        return TrendEntry(date: now, unit: s.unit, points: pts, rateKg: s.rateKgPerWeek, lastWeighIn: s.lastWeighIn)
    }
}

struct TrendWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let entry: TrendEntry
    var familyOverride: WidgetFamily?     // DEBUG gallery only; real widgets use the environment
    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        if let latest = entry.latest {
            switch family {
            case .accessoryInline: inline(latest)
            case .accessoryCircular: circular(latest)
            case .accessoryRectangular: rectangular(latest)
            case .systemMedium: medium(latest)
            default: small(latest)
            }
        } else {
            empty
        }
    }

    private func value(_ p: TrendPoint) -> String { Fmt.weight(p.trendKg, entry.unit) }
    private var rateText: String? { entry.rateKg.map { Fmt.rate($0, entry.unit) } }

    private func small(_ p: TrendPoint) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Trend Weight", systemImage: "scalemass.fill")
                .font(.caption.weight(.semibold)).foregroundStyle(.purple).widgetAccentable()
            BigValue(value: value(p), unit: entry.unit.rawValue, size: 32).privacySensitive()
            if let r = rateText { Text(r).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            Sparkline(points: entry.points, lineWidth: 2.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ p: TrendPoint) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Trend Weight", systemImage: "scalemass.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.purple)
                BigValue(value: value(p), unit: entry.unit.rawValue, size: 38).privacySensitive()
                if let r = rateText { Text(r).font(.subheadline.weight(.semibold)).foregroundStyle(.purple) }
                Spacer(minLength: 0)
                if let w = entry.lastWeighIn {
                    Text("Weighed \(w.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                }
            }
            Sparkline(points: entry.points).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
    }

    private func rectangular(_ p: TrendPoint) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Trend Weight").font(.caption2.weight(.semibold))
                Text("\(value(p)) \(entry.unit.rawValue)").font(.system(.headline, design: .rounded)).privacySensitive()
                if let r = rateText { Text(r).font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Sparkline(points: entry.points, lineWidth: 2).frame(width: 54)
        }
    }

    private func inline(_ p: TrendPoint) -> some View {
        let rate = rateText.map { " · \($0)" } ?? ""
        return Text("\(Image(systemName: "scalemass.fill")) \(value(p)) \(entry.unit.rawValue)\(rate)").privacySensitive()
    }

    private func circular(_ p: TrendPoint) -> some View {
        VStack(spacing: 0) {
            Image(systemName: "scalemass.fill").font(.caption2)
            Text(value(p)).font(.system(.headline, design: .rounded)).minimumScaleFactor(0.7).privacySensitive()
            Text(entry.unit.rawValue).font(.caption2)
        }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Image(systemName: "scalemass")
            Text("No weigh-ins yet").font(.caption).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

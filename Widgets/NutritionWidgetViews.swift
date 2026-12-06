import SwiftUI
import WidgetKit
import AppIntents
import NutritionCore
import NutritionModels

/// One entry for every widget: the snapshot the app wrote (nil until the app has run once).
struct SnapshotEntry: TimelineEntry {
    var date: Date
    var snap: WidgetSnapshot?
    var body: BodyMetricChoice = .bodyFat
}

enum BodyMetricChoice: String, AppEnum {
    case bodyFat, leanMass
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    static let caseDisplayRepresentations: [BodyMetricChoice: DisplayRepresentation] = [.bodyFat: "Body Fat", .leanMass: "Lean Mass"]
}

private func grouped(_ v: Double) -> String { Int(v.rounded()).formatted() }
private func points(_ values: [Double], now: Date = .now) -> [TrendPoint] {
    values.enumerated().map { i, v in TrendPoint(day: now.addingTimeInterval(-Double(values.count - 1 - i) * 86400), scaleKg: nil, trendKg: v) }
}

private struct WidgetEmpty: View {
    let symbol: String, text: String
    var body: some View {
        VStack(spacing: 4) { Image(systemName: symbol); Text(text).font(.caption).multilineTextAlignment(.center) }
            .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: calories and macros rings

struct RingsWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let snap: WidgetSnapshot?
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    private struct Item { var id: String; var title: String; var eaten: Double; var target: Double?; var unit: String; var color: Color; var glyph: String; var metric: RingColorMetric }
    private func items(_ s: WidgetSnapshot) -> [Item] {
        let cal = Item(id: "calories", title: "Calories", eaten: s.eatenKcal, target: s.targetKcal, unit: "KCAL", color: Color(rgb: RingOvershoot.base(.calories)), glyph: "flame.fill", metric: .calories)
        func macro(_ m: RingMacro) -> Item {
            switch m {
            case .protein: Item(id: "protein", title: "Protein", eaten: s.eatenProtein, target: s.targetProtein, unit: "G", color: Color(rgb: RingOvershoot.base(.protein)), glyph: "fish.fill", metric: .protein)
            case .carbs: Item(id: "carbs", title: "Carbs", eaten: s.eatenCarbs, target: s.targetCarbs, unit: "G", color: Color(rgb: RingOvershoot.base(.carbs)), glyph: "leaf.fill", metric: .carbs)
            case .fat: Item(id: "fat", title: "Fat", eaten: s.eatenFat, target: s.targetFat, unit: "G", color: Color(rgb: RingOvershoot.base(.fat)), glyph: "drop.fill", metric: .fat)
            }
        }
        return [cal] + MacroRingOrder.order(protein: s.targetProtein ?? 0, carbs: s.targetCarbs ?? 0, fat: s.targetFat ?? 0).map(macro)
    }
    private func specs(_ its: [Item]) -> [RingSpec] {
        its.map { RingSpec(id: $0.id, fraction: ($0.target ?? 0) > 0 ? $0.eaten / ($0.target ?? 1) : 0, color: $0.color, metric: $0.metric, glyph: $0.glyph) }
    }

    var body: some View {
        if let s = snap {
            let its = items(s)
            switch family {
            case .accessoryCircular: circular(s)
            case .accessoryRectangular: rectangular(s)
            case .systemMedium, .systemLarge, .systemExtraLarge: medium(s, its)
            default: small(s, its)
            }
        } else { WidgetEmpty(symbol: "circle.circle", text: "Open Nutrition once") }
    }

    private func left(_ s: WidgetSnapshot) -> (text: String, over: Bool)? {
        guard let t = s.targetKcal else { return nil }
        let d = t - s.eatenKcal; return (grouped(abs(d)), d < 0)
    }

    private func small(_ s: WidgetSnapshot, _ its: [Item]) -> some View {
        VStack(spacing: 6) {
            ConcentricRings(rings: specs(its), size: 98, animated: false).widgetAccentable()
            if let l = left(s) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(l.text).font(.system(.title3, weight: .bold)).monospacedDigit()
                    Text(l.over ? "kcal over" : "kcal left").font(.caption2).foregroundStyle(.secondary)
                }
            } else { Text("\(grouped(s.eatenKcal)) kcal").font(.system(.title3, weight: .bold)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func medium(_ s: WidgetSnapshot, _ its: [Item]) -> some View {
        HStack(spacing: 16) {
            ConcentricRings(rings: specs(its), size: 118, animated: false).widgetAccentable()
            VStack(alignment: .leading, spacing: 4) {
                ForEach(its, id: \.id) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(i.title).font(.system(size: 11, weight: .bold)).frame(width: 52, alignment: .leading)
                        (Text(grouped(i.eaten)).font(.system(size: 16, weight: .bold)).monospacedDigit()
                         + Text(i.target.map { " / \(grouped($0))" } ?? "").font(.system(size: 11, weight: .semibold))
                         + Text(" \(i.unit)").font(.system(size: 8, weight: .bold)))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(i.color)
                }
                if let l = left(s) { Text("\(l.text) kcal \(l.over ? "over" : "left")").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func circular(_ s: WidgetSnapshot) -> some View {
        let frac = (s.targetKcal ?? 0) > 0 ? min(1, s.eatenKcal / (s.targetKcal ?? 1)) : 0
        return Gauge(value: frac) { Image(systemName: "flame.fill") } currentValueLabel: { Text(left(s)?.text ?? grouped(s.eatenKcal)).minimumScaleFactor(0.6) }
            .gaugeStyle(.accessoryCircularCapacity)
    }

    private func rectangular(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Calories").font(.caption2.weight(.semibold))
            if let l = left(s) { Text("\(l.text) kcal \(l.over ? "over" : "left")").font(.system(.headline, design: .rounded)) }
            else { Text("\(grouped(s.eatenKcal)) kcal eaten").font(.headline) }
            Text("P \(grouped(max(0, (s.targetProtein ?? 0) - s.eatenProtein))) · C \(grouped(max(0, (s.targetCarbs ?? 0) - s.eatenCarbs))) · F \(grouped(max(0, (s.targetFat ?? 0) - s.eatenFat))) g left").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: expenditure

struct ExpenditureWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let snap: WidgetSnapshot?
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        if let s = snap, let e = s.expenditureKcal {
            switch family {
            case .accessoryRectangular: rect(s, e)
            case .accessoryCircular: VStack(spacing: 0) { Image(systemName: "flame.fill").font(.caption2); Text(grouped(e)).font(.system(.headline, design: .rounded)).minimumScaleFactor(0.6); Text("kcal").font(.caption2) }
            case .accessoryInline: Text("\(Image(systemName: "flame.fill")) \(grouped(e)) kcal/day")
            case .systemMedium: medium(s, e)
            default: small(s, e)
            }
        } else { WidgetEmpty(symbol: "flame", text: "No estimate yet") }
    }

    private func balance(_ s: WidgetSnapshot, _ e: Double) -> String? { s.eatenKcal < 1 ? nil : "\(grouped(abs(s.eatenKcal - e))) kcal \(s.eatenKcal < e ? "under" : "over")" }

    private func small(_ s: WidgetSnapshot, _ e: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Expenditure", systemImage: "flame.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange).widgetAccentable()
            BigValue(value: grouped(e), unit: "kcal/day", size: 30)
            Spacer(minLength: 0)
            Text(balance(s, e).map { "Today: \($0)" } ?? "Log food to see your balance").font(.caption).foregroundStyle(.secondary)
            if let c = s.expenditureConfidence { Text("\(c) confidence").font(.caption2).foregroundStyle(.tertiary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ s: WidgetSnapshot, _ e: Double) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Expenditure", systemImage: "flame.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.orange).widgetAccentable()
                BigValue(value: grouped(e), unit: "kcal/day", size: 38)
                if let c = s.expenditureConfidence { Text("\(c) confidence").font(.caption).foregroundStyle(.secondary) }
            }
            VStack(alignment: .leading, spacing: 6) {
                stat("Eaten today", "\(grouped(s.eatenKcal)) kcal")
                if let b = balance(s, e) { stat("Balance", b) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func stat(_ t: String, _ v: String) -> some View { VStack(alignment: .leading, spacing: 0) { Text(t).font(.caption).foregroundStyle(.secondary); Text(v).font(.system(.body, weight: .semibold)) } }
    private func rect(_ s: WidgetSnapshot, _ e: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Expenditure").font(.caption2.weight(.semibold))
            Text("\(grouped(e)) kcal/day").font(.system(.headline, design: .rounded))
            Text(balance(s, e).map { "Today: \($0)" } ?? "Log food for your balance").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: body fat / lean mass (configurable)

struct BodyWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let snap: WidgetSnapshot?
    var metric: BodyMetricChoice
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    private struct V { var title: String; var symbol: String; var tint: Color; var value: String; var unit: String; var delta: String; var series: [Double] }
    private func v(_ s: WidgetSnapshot) -> V? {
        switch metric {
        case .bodyFat:
            guard let p = s.bodyFatPercent else { return nil }
            return V(title: "Body Fat", symbol: "percent", tint: .pink, value: p.formatted(.number.precision(.fractionLength(1))), unit: "%",
                     delta: s.bodyFatChange90d.map { "\($0 < 0 ? "−" : "+")\(abs($0).formatted(.number.precision(.fractionLength(1)))) pts · 3 mo" } ?? "", series: s.bodyFatSeries)
        case .leanMass:
            guard let kg = s.leanKg else { return nil }
            return V(title: "Lean Mass", symbol: "figure.strengthtraining.traditional", tint: .cyan, value: Fmt.weight(kg, s.unit), unit: s.unit.rawValue,
                     delta: s.leanChange90dKg.map { "\($0 < 0 ? "−" : "+")\(Fmt.weight(abs($0), s.unit)) \(s.unit.rawValue) · 3 mo" } ?? "", series: s.leanSeries)
        }
    }

    var body: some View {
        if let s = snap, let x = v(s) {
            switch family {
            case .accessoryRectangular: rect(x)
            case .accessoryCircular: VStack(spacing: 0) { Image(systemName: x.symbol).font(.caption2); Text(x.value).font(.system(.headline, design: .rounded)).minimumScaleFactor(0.6).privacySensitive(); Text(x.unit).font(.caption2) }
            case .accessoryInline: Text("\(Image(systemName: x.symbol)) \(x.title) \(x.value) \(x.unit)").privacySensitive()
            case .systemMedium: medium(x)
            default: small(x)
            }
        } else { WidgetEmpty(symbol: "figure.arms.open", text: "No readings yet") }
    }

    private func small(_ x: V) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(x.title, systemImage: x.symbol).font(.caption.weight(.semibold)).foregroundStyle(x.tint).widgetAccentable()
            BigValue(value: x.value, unit: x.unit, size: 32).privacySensitive()
            Text(x.delta).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
            Spacer(minLength: 0)
            Sparkline(points: points(x.series), lineWidth: 2.5).privacySensitive()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func medium(_ x: V) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Label(x.title, systemImage: x.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(x.tint).widgetAccentable()
                BigValue(value: x.value, unit: x.unit, size: 38).privacySensitive()
                Text(x.delta).font(.subheadline).foregroundStyle(.secondary).privacySensitive()
            }
            Sparkline(points: points(x.series)).frame(maxWidth: .infinity).padding(.vertical, 6).privacySensitive()
        }
    }
    private func rect(_ x: V) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(x.title).font(.caption2.weight(.semibold))
                Text("\(x.value) \(x.unit)").font(.system(.headline, design: .rounded)).privacySensitive()
                Text(x.delta).font(.caption2).foregroundStyle(.secondary).privacySensitive()
            }
            Spacer(minLength: 0)
            Sparkline(points: points(x.series), lineWidth: 2).frame(width: 54).privacySensitive()
        }
    }
}

// MARK: weight + body (large)

struct WeightAndBodyWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let snap: WidgetSnapshot?
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        if let s = snap, let kg = s.trendKg {
            VStack(alignment: .leading, spacing: family == .systemLarge ? 14 : 8) {
                Label("Weight & Body", systemImage: "square.grid.2x2.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.purple).widgetAccentable()
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        BigValue(value: Fmt.weight(kg, s.unit), unit: s.unit.rawValue, size: family == .systemLarge ? 44 : 34).privacySensitive()
                        if let r = s.rateKgPerWeek { Text(Fmt.rate(r, s.unit)).font(.footnote).foregroundStyle(.secondary).privacySensitive() }
                    }
                    Spacer()
                    Sparkline(points: points(s.weightSeriesKg)).frame(width: family == .systemLarge ? 140 : 100, height: family == .systemLarge ? 60 : 40).privacySensitive()
                }
                HStack(spacing: 10) {
                    tile("Body Fat", "percent", .pink, s.bodyFatPercent.map { $0.formatted(.number.precision(.fractionLength(1))) + " %" }, s.bodyFatSeries)
                    tile("Lean Mass", "figure.strengthtraining.traditional", .cyan, s.leanKg.map { Fmt.weight($0, s.unit) + " " + s.unit.rawValue }, s.leanSeries)
                }
                if family == .systemLarge, let e = s.expenditureKcal {
                    HStack { Label("Expenditure", systemImage: "flame.fill").font(.footnote.weight(.semibold)).foregroundStyle(.orange); Spacer(); Text("\(grouped(e)) kcal/day").font(.system(.body, weight: .semibold)) }
                }
            }
        } else { WidgetEmpty(symbol: "scalemass", text: "No weigh-ins yet") }
    }
    private func tile(_ t: String, _ symbol: String, _ c: Color, _ value: String?, _ series: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(t, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(c)
            Text(value ?? "—").font(.system(.title3, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7).privacySensitive()
            if family == .systemLarge { Sparkline(points: points(series), lineWidth: 2).frame(height: 28).privacySensitive() }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: quick log

/// Calories left (and each macro left, on medium) with two buttons that open the app on Add Food or Log Weight.
struct QuickLogWidgetView: View {
    @Environment(\.widgetFamily) private var envFamily
    let snap: WidgetSnapshot?
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? envFamily }
    private let green = Color(rgb: RingOvershoot.base(.calories))

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) { headline; if let s = snap { macros(s) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 8) { foodButton(compact: false); weightButton(compact: false) }.frame(width: 128)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                headline
                Spacer(minLength: 0)
                HStack(spacing: 8) { foodButton(compact: true); weightButton(compact: true) }
            }
        }
    }

    @ViewBuilder private var headline: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("Calories", systemImage: "flame.fill").font(.caption.weight(.semibold)).foregroundStyle(green).widgetAccentable()
            if let s = snap, let left = s.kcalLeft(on: .now) {
                Text(grouped(abs(left))).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(left < 0 ? "kcal over" : "kcal left").font(.caption).foregroundStyle(.secondary)
            } else if let s = snap {
                Text(grouped(s.eatenKcal)).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text("kcal eaten").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Open Nutrition once").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func macros(_ s: WidgetSnapshot) -> some View {
        let rows: [(String, Double?, Double, RingColorMetric)] = [("Protein", s.targetProtein, s.eatenProtein, .protein), ("Carbs", s.targetCarbs, s.eatenCarbs, .carbs), ("Fat", s.targetFat, s.eatenFat, .fat)]
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(rows, id: \.0) { m in
                if let t = m.1 {
                    HStack(spacing: 4) {
                        Text(m.0).font(.caption2.weight(.semibold)).foregroundStyle(Color(rgb: RingOvershoot.base(m.3)))
                        Text(t - m.2 >= 0 ? "\(grouped(t - m.2)) g left" : "\(grouped(m.2 - t)) g over").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .lineLimit(1)
                }
            }
        }
    }

    private func foodButton(compact: Bool) -> some View {
        Button(intent: OpenAddFoodIntent()) {
            Label("Log Food", systemImage: "fork.knife").labelStyle(QuickLogLabelStyle(compact: compact)).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain).foregroundStyle(green)
        .accessibilityLabel("Log Food")
    }

    private func weightButton(compact: Bool) -> some View {
        Button(intent: OpenLogWeightIntent()) {
            Label("Weight", systemImage: "scalemass.fill").labelStyle(QuickLogLabelStyle(compact: compact)).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain).foregroundStyle(.purple)
        .accessibilityLabel("Log Weight")
    }
}

/// Icon only on the small widget (two buttons side by side), icon and title on medium.
private struct QuickLogLabelStyle: LabelStyle {
    let compact: Bool
    func makeBody(configuration: Configuration) -> some View {
        Group {
            if compact { configuration.icon.font(.body.weight(.semibold)) }
            else { HStack(spacing: 5) { configuration.icon; configuration.title }.font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(.vertical, compact ? 8 : 7)
        .frame(maxWidth: .infinity)
        .background(.foreground.opacity(0.15), in: Capsule())
    }
}

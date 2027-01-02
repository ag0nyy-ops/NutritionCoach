import SwiftUI
import NutritionCore
import NutritionModels

enum WeightRange: String, CaseIterable, Identifiable {
    case week = "W", month = "M", threeMonths = "3M", sixMonths = "6M", year = "Y", all = "All"
    var id: String { rawValue }
    var long: String { switch self { case .week: "the week"; case .month: "the month"; case .threeMonths: "3 months"; case .sixMonths: "6 months"; case .year: "the year"; case .all: "all time" } }
    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .threeMonths: 90
        case .sixMonths: 180
        case .year: 365
        case .all: nil
        }
    }
}

enum MetricKind: String, CaseIterable { case weight, bodyFat, leanMass }

/// Everything that differs between the metrics that share the chart: names, units, colour, valid range.
struct MetricSpec {
    let kind: MetricKind
    var isMass: Bool { kind != .bodyFat }
    var title: String { switch kind { case .weight: "Trend Weight"; case .bodyFat: "Body Fat"; case .leanMass: "Lean Mass" } }
    var symbol: String { switch kind { case .weight: "scalemass.fill"; case .bodyFat: "percent"; case .leanMass: "figure.strengthtraining.traditional" } }
    var tint: Color { switch kind { case .weight: .purple; case .bodyFat: .pink; case .leanMass: .teal } }
    /// What a single reading is called on the inspect strip.
    var rawLabel: String { kind == .weight ? "SCALE" : "READING" }
    /// Weight has a goal, a projection and a weekly rate; body composition just shows change over the range.
    var hasGoalAndRate: Bool { kind == .weight }
    /// Stored kg for mass, percent points for body fat.
    var validRange: ClosedRange<Double> { switch kind { case .weight: 20...400; case .bodyFat: 2...70; case .leanMass: 10...300 } }

    func display(_ stored: Double, _ unit: WeightUnit) -> Double { isMass ? unit.fromKg(stored) : stored }
    func stored(fromDisplay v: Double, _ unit: WeightUnit) -> Double { isMass ? unit.toKg(v) : v }
    func unitLabel(_ unit: WeightUnit) -> String { isMass ? unit.rawValue : "%" }
    func deltaLabel(_ unit: WeightUnit) -> String { isMass ? unit.rawValue : "pts" }
    func minPad(_ unit: WeightUnit) -> Double { isMass ? (unit == .lb ? 0.4 : 0.2) : 0.3 }
    func format(_ stored: Double, _ unit: WeightUnit) -> String { display(stored, unit).formatted(.number.precision(.fractionLength(1))) }
    func formatDelta(_ stored: Double, _ unit: WeightUnit) -> String { Fmt.signed(display(stored, unit)) + " " + deltaLabel(unit) }

    /// Body-composition readings are noisier and sparser than daily weigh-ins; scale the noise floors to the metric.
    func trendConfig(_ base: TrendConfig) -> TrendConfig {
        guard kind != .weight else { return base }
        var c = base
        c.minSigma = kind == .bodyFat ? 0.5 : 0.3
        c.initialSigma = c.minSigma
        return c
    }
}

/// Daily trend series for one metric (weight, body fat or lean mass), plus its rate and what the chart can sensibly show.
struct MetricSeries {
    let all: [TrendPoint]
    let rate: RateEstimate?

    /// `through`: carry the trend forward to this date (weight: today). nil = end at the last reading.
    init(values: [(date: Date, value: Double)], config: TrendConfig, through: Date? = nil) {
        all = TrendWeight.compute(values.map { WeighIn(date: $0.date, kg: $0.value) }, config: config, through: through)
        rate = TrendWeight.rate(all)
    }
    init(entries: [WeightEntry], config: TrendConfig) {
        self.init(values: entries.map { ($0.date, $0.kg) }, config: config, through: .now)
    }

    var latest: TrendPoint? { all.last }
    var rateKg: Double? { rate?.kgPerWeek }
    var ratePercent: Double? { guard let r = rate, let l = all.last, l.trendKg > 0 else { return nil }; return r.kgPerWeek / l.trendKg * 100 }
    var rawCount: Int { all.filter { $0.scaleKg != nil }.count }

    func slice(_ range: WeightRange) -> [TrendPoint] { Self.slice(all, range) }
    static func slice(_ points: [TrendPoint], _ range: WeightRange) -> [TrendPoint] {
        guard let d = range.days else { return points }
        return Array(points.suffix(d + 1))
    }

    /// A 7-day average needs a few readings per week to mean anything.
    var canShow7Day: Bool { all.count >= 14 && Double(rawCount) / Double(all.count) * 7 >= 3 }
    /// Weekly averages need at least three weeks.
    var canShowWeekly: Bool { Averages.weekly(all).count >= 3 }
}

typealias WeightSeries = MetricSeries

/// Trend settings as live, observable preferences (app group defaults).
struct TrendPrefs: DynamicProperty {
    @AppStorage(SettingsKey.weightUnit, store: SharedStore.defaults) var unit: WeightUnit = .lb
    @AppStorage(SettingsKey.trendAlpha, store: SharedStore.defaults) var alpha = TrendWeight.defaultAlpha
    @AppStorage(SettingsKey.dailyPick, store: SharedStore.defaults) var pick: DailyPick = .earliest
    @AppStorage(SettingsKey.dampenOutliers, store: SharedStore.defaults) var dampen = true
    var config: TrendConfig { TrendConfig(alpha: alpha, dailyPick: pick, dampenOutliers: dampen) }
}

enum Fmt {
    static func weight(_ kg: Double, _ unit: WeightUnit) -> String {
        unit.fromKg(kg).formatted(.number.precision(.fractionLength(1)))
    }
    /// "+0.6" / "−0.6"; a value that rounds to zero gets no sign.
    static func signed(_ v: Double, digits: Int = 1) -> String {
        let m = Foundation.pow(10, Double(digits))
        let r = (v * m).rounded() / m
        return (r < 0 ? "−" : r > 0 ? "+" : "") + abs(r).formatted(.number.precision(.fractionLength(digits)))
    }
    static func signedWeight(_ kg: Double, _ unit: WeightUnit) -> String { signed(unit.fromKg(kg)) + " \(unit.rawValue)" }
    static func rate(_ kgPerWeek: Double, _ unit: WeightUnit) -> String { signedWeight(kgPerWeek, unit) + "/wk" }
}

/// Health-style big rounded number built from text styles, so it scales with Dynamic Type like system text.
struct BigValue: View {
    let value: String, unit: String
    private let large: Bool
    init(value: String, unit: String, size: CGFloat = 34) { self.value = value; self.unit = unit; large = size >= 34 }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            // SF Pro Rounded, like every number in Health and Fitness; the unit is smaller and gray beside it
            Text(value).font(.system(large ? .largeTitle : .title, design: .rounded, weight: .bold)).monospacedDigit()
                .contentTransition(.numericText()).animation(.snappy, value: value)
            Text(unit).font(.system(large ? .title3 : .headline, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }
}

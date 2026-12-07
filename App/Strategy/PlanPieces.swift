import SwiftUI
import NutritionCore
import HealthDesign

// The pieces the goal setup and the Plan tab's rate screen share, so the two show a rate the same way: the number big, a plain word for it,
// and what it means for the day (calories, macros, the goal date) right under the slider.

/// A rate in one plain word, by share of body weight a week. Over 1% a week is "Aggressive": allowed, with a one-line note.
enum Pace {
    static func word(_ kind: GoalKind, kgPerWeek: Double, weightKg: Double?) -> String {
        guard let w = weightKg, w > 0 else { return kind == .lose ? "Losing" : "Gaining" }
        let pct = abs(kgPerWeek) / w * 100
        switch kind {
        case .lose: return pct < 0.4 ? "Gentle" : pct < 0.75 ? "Moderate" : pct <= StrategyLimits.fastCutPercentPerWeek + 1e-9 ? "Fast" : "Aggressive"
        case .gain: return pct < 0.2 ? "Lean" : pct < 0.35 ? "Moderate" : "Fast"
        case .maintain: return "Holding"
        }
    }
}

/// "−1.0 lb/wk   Moderate": the rate in big rounded type with its unit in gray, and the pace word on the right.
struct RateHeadline: View {
    let kind: GoalKind
    let rate: Double                    // display units a week, positive
    let unit: WeightUnit
    let weightKg: Double?

    var body: some View {
        let number = "\(kind == .lose ? "−" : "+")\(rate.formatted(.number.precision(.fractionLength(1))))"
        let word = Pace.word(kind, kgPerWeek: unit.toKg(rate), weightKg: weightKg)
        HStack(alignment: .firstTextBaseline) {
            // one Text, so it reads "−1.0 lb/wk" as a whole
            Text("\(Text(number).font(Theme.Typography.metricLarge)) \(Text("\(unit.rawValue)/wk").font(Theme.Typography.unit).foregroundStyle(.secondary))")
                .monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 8)
            Text(word).font(Theme.Typography.category).foregroundStyle(word == "Aggressive" ? Color.orange : Color.secondary)
        }
        .animation(.snappy, value: rate)
    }
}

/// The one line shown on an aggressive cut. A note, not a block.
struct FastCutNote: View {
    var body: some View {
        Label("Aggressive. Expect more hunger; protein stays high to keep muscle.", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote).foregroundStyle(.orange)
    }
}

/// What a rate gives you, live: daily calories big, the three macros under it, and the day you'd reach the goal.
struct PlanResult: View {
    let kcal: Double
    let macros: MacroTargets
    let goalDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Daily Calories", systemImage: "flame.fill").font(Theme.Typography.category).foregroundStyle(Color.calories)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(NumFmt.grouped(kcal)).metricValue(Theme.Typography.metricLarge)
                    Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            HStack(alignment: .top) {
                macro("Protein", macros.protein, .protein); Spacer(); macro("Carbs", macros.carbs, .carbs); Spacer(); macro("Fat", macros.fat, .fat)
            }
            if let goalDate {
                LabeledContent("Goal Date") {
                    Text(dateText(goalDate)).foregroundStyle(Color.actionGreen)
                }
            }
        }
        .padding(.vertical, 4)
        .animation(.snappy, value: kcal)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("plan-result")
    }

    /// "March 14" this year, "Mar 14, 2027" after it.
    private func dateText(_ d: Date) -> String {
        let style: Date.FormatStyle = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
            ? .dateTime.month(.wide).day() : .dateTime.month(.abbreviated).day().year()
        return d.formatted(style)
    }

    private func macro(_ name: String, _ grams: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(Theme.Typography.category).foregroundStyle(color)
            Text("\(Text(NumFmt.int(grams)).font(Theme.Typography.metricMedium))\(Text("g").font(Theme.Typography.unit).foregroundStyle(.secondary))")
                .monospacedDigit().contentTransition(.numericText())
        }
    }
}

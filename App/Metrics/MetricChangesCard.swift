import SwiftUI
import NutritionCore
import NutritionModels

enum ChangeColor {
    /// Green = toward your goal, red = away, primary when there's no goal for this metric.
    static func tint(_ ch: TrendChange?, _ goal: GoalKind?) -> Color {
        guard let ch, let goal else { return .primary }
        switch goal.alignment(ofChangeKg: ch.kg) {
        case .good: return .green
        case .bad: return .red
        case .neutral: return .secondary
        }
    }

    /// The same meaning without colour, for Differentiate Without Color: a check toward your goal, a cross away from it.
    static func symbol(_ ch: TrendChange?, _ goal: GoalKind?) -> String? {
        guard let ch, let goal else { return nil }
        switch goal.alignment(ofChangeKg: ch.kg) {
        case .good: return "checkmark.circle.fill"
        case .bad: return "xmark.circle.fill"
        case .neutral: return nil
        }
    }
}

/// The check or cross beside a change, only when Differentiate Without Color is on (otherwise the colour already says it).
private struct ChangeMark: View {
    let ch: TrendChange?
    let goal: GoalKind?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColor
    var body: some View {
        if noColor, let name = ChangeColor.symbol(ch, goal) {
            Image(systemName: name).foregroundStyle(ChangeColor.tint(ch, goal))
                .accessibilityLabel(name.hasPrefix("checkmark") ? "toward your goal" : "away from your goal")
        }
    }
}

/// "How much has it moved" over the SAME range the chart above is showing (one range picker per page, W / M / 3M / 6M / Y / All).
/// Tap for the table of every period. Any metric.
struct MetricChangesCard: View {
    let spec: MetricSpec
    let points: [TrendPoint]
    let unit: WeightUnit
    var goal: GoalKind?
    let range: WeightRange
    @State private var showTable = false

    var body: some View {
        let ch = TrendWeight.change(points, days: range.days)
        Button { showTable = true } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    Text(ch.map { "\(spec.formatDelta($0.kg, unit)) · \(Fmt.signed($0.percent, digits: 1))%" } ?? "Not enough history yet")
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(ch == nil ? Color.secondary : ChangeColor.tint(ch, goal))
                    ChangeMark(ch: ch, goal: goal)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            } label: { Text("Over \(range.long)") }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every period")
        .sheet(isPresented: $showTable) { MetricChangesSheet(spec: spec, points: points, unit: unit, goal: goal) }
    }
}

/// The full table: every period, in the metric's units and as a percentage.
struct MetricChangesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColor
    let spec: MetricSpec
    let points: [TrendPoint]
    let unit: WeightUnit
    let goal: GoalKind?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(WeightRange.allCases) { w in
                        let ch = TrendWeight.change(points, days: w.days)
                        HStack {
                            Text(w.long.prefix(1).uppercased() + w.long.dropFirst())
                            Spacer()
                            if let ch {
                                Text(spec.formatDelta(ch.kg, unit)).frame(minWidth: 80, alignment: .trailing)
                                Text(Fmt.signed(ch.percent, digits: 2) + "%").frame(minWidth: 64, alignment: .trailing)
                                ChangeMark(ch: ch, goal: goal)
                            } else {
                                Text("—").foregroundStyle(.tertiary)
                            }
                        }
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(ch == nil ? Color.secondary : ChangeColor.tint(ch, goal))
                        .accessibilityElement(children: .combine)
                    }
                } footer: {
                    if goal != nil { Text(noColor ? "A check moves toward your goal, a cross away from it." : "Green moves toward your goal, red away from it.") }
                }
            }
            .navigationTitle("\(spec.title) Changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
        .shortSheet()
    }
}

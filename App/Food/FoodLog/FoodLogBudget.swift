import SwiftUI
import NutritionCore
import MacroBudgetLogic
import HealthDesign

/// The top of the Food tab (from food log design 4): what's left today, big. Each bar is the budget itself and drains from the right as you eat,
/// so a full bar means untouched and an empty one means spent. Past the target the bar turns amber and grows with the overage.
struct FoodLogBudgetPanel: View {
    let budget: MacroBudget
    let isToday: Bool
    var onOpenPlan: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if budget.hasTarget {
                hero
                FoodLogBudgetBar(line: budget.calories, color: Theme.Palette.calories, height: 18)
                VStack(spacing: Theme.Spacing.sm) {
                    FoodLogBudgetRow(name: "Protein", symbol: Theme.Symbol.protein, line: budget.protein, color: Theme.Palette.protein)
                    FoodLogBudgetRow(name: "Carbs", symbol: Theme.Symbol.carbs, line: budget.carbs, color: Theme.Palette.carbs)
                    FoodLogBudgetRow(name: "Fat", symbol: Theme.Symbol.fat, line: budget.fat, color: Theme.Palette.fat)
                }
            } else {
                noTarget
            }
        }
        .healthCard(padding: Theme.Spacing.lg)
    }

    /// The screen's one hero number: a fixed size, bigger than `metricHero`, in the kit's rounded bold.
    private var heroFont: Font {
        .system(size: typeSize.isAccessibilitySize ? 44 : 58, weight: .bold, design: .rounded)
    }

    /// "1,240 kcal left" is one line of text, so VoiceOver and the UI tests read the number and what it means together.
    private var hero: some View {
        let cal = budget.calories
        let number = Text(NumFmt.grouped(abs(cal.left))).font(heroFont).monospacedDigit()
            .foregroundStyle(cal.isOver ? Theme.Palette.caloriesOver : Color.primary)
        let unit = Text(cal.isOver ? "kcal over" : "kcal left").font(Theme.Typography.unit).foregroundStyle(.secondary)
        let headline = Text("\(number) \(unit)")
            .contentTransition(.numericText())
            .animation(Theme.Motion.snappy, value: cal.left)
            .lineLimit(1).minimumScaleFactor(0.6)
        let eaten = VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Theme.Spacing.hairline) {
            Text("\(NumFmt.grouped(cal.eaten)) kcal eaten").monospacedDigit()
            Text("of \(NumFmt.grouped(cal.target)) kcal").monospacedDigit()
        }
        .font(Theme.Typography.footnote).foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)

        return VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            Label(cal.isOver ? "Over the budget" : (isToday ? "Left today" : "Left that day"), systemImage: Theme.Symbol.calories)
                .font(Theme.Typography.category)
                .foregroundStyle(cal.isOver ? Theme.Palette.caloriesOver : Theme.Palette.calories)
                .accessibilityHidden(true)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) { headline; eaten }
            } else {
                HStack(alignment: .lastTextBaseline) { headline; Spacer(minLength: Theme.Spacing.xs); eaten }
            }
        }
    }

    private var eatenItems: [(label: String, value: Double, color: Color)] {
        [(label: "kcal", value: budget.calories.eaten, color: Theme.Palette.calories), (label: "P", value: budget.protein.eaten, color: Theme.Palette.protein),
         (label: "C", value: budget.carbs.eaten, color: Theme.Palette.carbs), (label: "F", value: budget.fat.eaten, color: Theme.Palette.fat)]
    }

    private var noTarget: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("No budget yet").font(Theme.Typography.cardTitle)
            Text("Set your targets in Plan and this shows what's left every day.").font(Theme.Typography.detail).foregroundStyle(.secondary)
            HStack(spacing: Theme.Spacing.md) {
                ForEach(eatenItems, id: \.label) { item in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(NumFmt.int(item.value)).metricValue(Theme.Typography.metricMedium).foregroundStyle(item.color)
                        Text("\(item.label) eaten").font(Theme.Typography.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Button("Open Plan", action: onOpenPlan).buttonStyle(.healthSecondary)
        }
    }
}

private struct FoodLogBudgetRow: View {
    let name: String
    let symbol: String
    let line: BudgetLine
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                Label(name, systemImage: symbol).font(Theme.Typography.category).foregroundStyle(color)
                Spacer(minLength: Theme.Spacing.xxs)
                Text(NumFmt.int(line.isOver ? -line.left : line.left))
                    .metricValue(Theme.Typography.metricSmall)
                    .foregroundStyle(line.isOver ? Theme.Palette.caloriesOver : Color.primary)
                    .animation(Theme.Motion.snappy, value: line.left)
                Text(line.isOver ? "g over" : "g left").font(Theme.Typography.unit).foregroundStyle(.secondary)
                Text("of \(NumFmt.int(line.target)) g").font(Theme.Typography.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            FoodLogBudgetBar(line: line, color: color, height: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(line.isOver ? "\(NumFmt.int(-line.left)) grams over, target \(NumFmt.int(line.target))"
                                        : "\(NumFmt.int(line.left)) grams left of \(NumFmt.int(line.target))")
    }
}

/// A budget bar: the coloured part is what's left. Over the target it shows the overage in amber instead.
struct FoodLogBudgetBar: View {
    let line: BudgetLine
    let color: Color
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Surface.fill)
                if line.isOver {
                    Capsule().fill(Theme.Palette.caloriesOver).frame(width: max(height, w * line.overFraction))
                } else if line.left > 0 {
                    Capsule().fill(color.gradient).frame(width: max(height, w * (1 - line.usedFraction)))
                }
            }
        }
        .frame(height: height)
        .animation(Theme.Motion.snappy, value: line)
        .accessibilityHidden(true)
    }
}

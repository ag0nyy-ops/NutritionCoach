import SwiftUI
import NutritionCore
import MacroBudgetLogic

/// The top of the page: what's left today, big. Each bar is the budget itself and drains from the right as you eat,
/// so a full bar means untouched and an empty one means spent. Past the target the bar turns amber and grows with the overage.
struct MacroBudgetPanel: View {
    let budget: MacroBudget
    let isToday: Bool
    var onOpenPlan: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if budget.hasTarget {
                hero
                BudgetBar(line: budget.calories, color: .calories, height: 18)
                VStack(spacing: 14) {
                    MacroBudgetRow(name: "Protein", line: budget.protein, color: .protein)
                    MacroBudgetRow(name: "Carbs", line: budget.carbs, color: .carbs)
                    MacroBudgetRow(name: "Fat", line: budget.fat, color: .fat)
                }
            } else {
                noTarget
            }
        }
        .foodCard(padding: 18)
    }

    private var hero: some View {
        let cal = budget.calories
        let number = HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(NumFmt.grouped(abs(cal.left)))
                .font(.system(size: typeSize.isAccessibilitySize ? 44 : 58, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(cal.isOver ? Color.caloriesOver : .primary)
                .rolling(cal.left)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text("kcal").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
        }
        let eaten = VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text("\(NumFmt.grouped(cal.eaten)) eaten").monospacedDigit()
            Text("of \(NumFmt.grouped(cal.target))").monospacedDigit()
        }
        .font(.footnote).foregroundStyle(.secondary)

        return VStack(alignment: .leading, spacing: 2) {
            Text(cal.isOver ? "Over today's budget by" : (isToday ? "Left today" : "Left that day"))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { number; eaten }
            } else {
                HStack(alignment: .lastTextBaseline) { number; Spacer(minLength: 8); eaten }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cal.isOver ? "\(NumFmt.grouped(-cal.left)) calories over" : "\(NumFmt.grouped(cal.left)) calories left")
        .accessibilityValue("\(NumFmt.grouped(cal.eaten)) eaten of \(NumFmt.grouped(cal.target))")
    }

    private var eatenItems: [(label: String, value: Double, color: Color)] {
        [(label: "kcal", value: budget.calories.eaten, color: Color.calories), (label: "P", value: budget.protein.eaten, color: Color.protein),
         (label: "C", value: budget.carbs.eaten, color: Color.carbs), (label: "F", value: budget.fat.eaten, color: Color.fat)]
    }

    private var noTarget: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No budget yet").font(.title3.weight(.bold))
            Text("Set your targets in Plan and this shows what's left every day.").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 16) {
                ForEach(eatenItems, id: \.label) { item in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(NumFmt.int(item.value)).font(.headline).monospacedDigit().foregroundStyle(item.color)
                        Text("\(item.label) eaten").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Button("Open Plan", action: onOpenPlan).buttonStyle(.bordered).tint(.primary)
        }
    }
}

private struct MacroBudgetRow: View {
    let name: String
    let line: BudgetLine
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(name).font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text(line.isOver ? "\(NumFmt.int(-line.left)) g over" : "\(NumFmt.int(line.left)) g left")
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .foregroundStyle(line.isOver ? Color.caloriesOver : color)
                    .rolling(line.left)
                Text("of \(NumFmt.int(line.target))").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            BudgetBar(line: line, color: color, height: 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(line.isOver ? "\(NumFmt.int(-line.left)) grams over, target \(NumFmt.int(line.target))"
                                        : "\(NumFmt.int(line.left)) grams left of \(NumFmt.int(line.target))")
    }
}

/// A budget bar: the coloured part is what's left. Over the target it shows the overage in amber instead.
struct BudgetBar: View {
    let line: BudgetLine
    let color: Color
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                if line.isOver {
                    Capsule().fill(Color.caloriesOver).frame(width: max(height, w * line.overFraction))
                } else if line.left > 0 {
                    Capsule().fill(color.gradient).frame(width: max(height, w * (1 - line.usedFraction)))
                }
            }
        }
        .frame(height: height)
        .animation(.snappy, value: line)
        .accessibilityHidden(true)
    }
}

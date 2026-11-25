import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

// MARK: grid

/// kcal, P, C, F as fixed-width cells with monospaced digits, so every row lines up with the column header.
/// `tinted` colours each column with its metric colour (subtotals and the day's total).
struct LedgerNumbers: View {
    let n: Nutrition
    var emphasis = false
    var dim = false
    var struck = false
    var tinted = false
    @ScaledMetric(relativeTo: .subheadline) private var k: CGFloat = 1

    var body: some View {
        HStack(spacing: 0) {
            cell(LedgerFormat.whole(n.kcal), LedgerTheme.kcalWidth, LedgerTheme.kcalColor)
            cell(LedgerFormat.whole(n.protein), LedgerTheme.macroWidth, LedgerTheme.proteinColor)
            cell(LedgerFormat.whole(n.carbs), LedgerTheme.macroWidth, LedgerTheme.carbsColor)
            cell(LedgerFormat.whole(n.fat), LedgerTheme.macroWidth, LedgerTheme.fatColor)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(LedgerFormat.whole(n.kcal)) calories, \(LedgerFormat.whole(n.protein)) protein, \(LedgerFormat.whole(n.carbs)) carbs, \(LedgerFormat.whole(n.fat)) fat")
    }

    private func cell(_ s: String, _ w: CGFloat, _ tint: Color) -> some View {
        Text(s)
            .font(LedgerTheme.cell)
            .fontWeight(emphasis ? .semibold : .regular)
            .monospacedDigit()
            .strikethrough(struck)
            .foregroundStyle(dim || struck ? LedgerTheme.muted : (tinted ? tint : LedgerTheme.fg))
            .contentTransition(.numericText())
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: w * k, alignment: .trailing)
    }
}

/// The pinned column header: # / Item / Qty / kcal / P / C / F, each number column in its metric colour.
struct LedgerColumnHeader: View {
    @ScaledMetric(relativeTo: .subheadline) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                head("#").frame(width: 24 * k, alignment: .leading)
                head("Item").frame(maxWidth: .infinity, alignment: .leading)
                if !type.isAccessibilitySize {
                    head("Qty").padding(.trailing, Theme.Spacing.xxs).frame(width: LedgerTheme.qtyWidth * k, alignment: .trailing)
                    head("kcal", LedgerTheme.kcalColor).frame(width: LedgerTheme.kcalWidth * k, alignment: .trailing)
                    head("P", LedgerTheme.proteinColor).frame(width: LedgerTheme.macroWidth * k, alignment: .trailing)
                    head("C", LedgerTheme.carbsColor).frame(width: LedgerTheme.macroWidth * k, alignment: .trailing)
                    head("F", LedgerTheme.fatColor).frame(width: LedgerTheme.macroWidth * k, alignment: .trailing)
                }
            }
            .padding(.horizontal, Theme.Spacing.screenMargin).padding(.vertical, Theme.Spacing.xs)
            LedgerRule()
        }
        .background(LedgerTheme.bg)
        .accessibilityHidden(true)
    }

    private func head(_ s: String, _ tint: Color? = nil) -> some View {
        Text(s).font(Theme.Typography.caption.weight(.semibold)).foregroundStyle(tint ?? LedgerTheme.muted)
    }
}

// MARK: day bar

struct LedgerDayBar: View {
    let session: LedgerSession
    @Environment(\.healthAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                LedgerLabel(text: "Food log", tint: accent.color)
                Spacer()
                if session.isToday { LedgerStamp(text: "Today") } else { LedgerStamp(text: "Past day", kind: .dashed) }
            }
            HStack(spacing: Theme.Spacing.xs) {
                Button { session.step(-1) } label: { Image(systemName: "chevron.left").frame(width: 24) }
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityLabel("Previous day")
                Text(title)
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(LedgerTheme.fg)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
                Button { session.step(1) } label: { Image(systemName: "chevron.right").frame(width: 24) }
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityLabel("Next day")
                if !session.isToday {
                    Button("Today") { session.goToday() }.buttonStyle(LedgerButtonStyle(filled: true))
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.screenMargin).padding(.top, Theme.Spacing.xs).padding(.bottom, Theme.Spacing.sm)
        .background(LedgerTheme.bg)
        .sensoryFeedback(.selection, trigger: session.day)
    }

    private var title: String {
        session.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}

/// The inline note after the log moved itself back to today.
struct LedgerNotice: View {
    let text: String
    let onDismiss: () -> Void
    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            LedgerStamp(text: "Reset", kind: .dashed)
            Text(text).font(Theme.Typography.footnote).foregroundStyle(LedgerTheme.fg).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(Theme.Typography.footnote.weight(.bold))
                    .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight)
            }
            .buttonStyle(.plain)
            .foregroundStyle(LedgerTheme.muted)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, Theme.Spacing.sm)
        .background(LedgerTheme.panel, in: Theme.Shapes.tile)
        .padding(.horizontal, Theme.Spacing.screenMargin).padding(.vertical, Theme.Spacing.xs)
    }
}

// MARK: meal section header

struct LedgerMealHeader: View {
    let number: Int
    let meal: Meal
    let count: Int
    let total: Nutrition
    @ScaledMetric(relativeTo: .subheadline) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(String(format: "%02d", number))
                .font(Theme.Typography.caption.weight(.semibold)).monospacedDigit().foregroundStyle(LedgerTheme.muted)
                .frame(width: 24 * k, alignment: .leading)
            Text(meal.name)
                .font(Theme.Typography.cardTitle).foregroundStyle(LedgerTheme.fg)
                .lineLimit(1)
            Text(count == 1 ? "  1 item" : "  \(count) items")
                .font(Theme.Typography.footnote).foregroundStyle(LedgerTheme.muted)
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.xxs)
            if count > 0 && !type.isAccessibilitySize { LedgerNumbers(n: total, emphasis: true, tinted: true) }
            else if count > 0 {
                Text("\(LedgerFormat.whole(total.kcal)) kcal")
                    .font(LedgerTheme.cell).fontWeight(.semibold).monospacedDigit().foregroundStyle(LedgerTheme.kcalColor)
            }
        }
        .padding(.horizontal, Theme.Spacing.screenMargin).padding(.top, Theme.Spacing.md).padding(.bottom, Theme.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LedgerTheme.bg)
        .textCase(nil)
        .listRowInsets(EdgeInsets())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: entry row

/// One logged food. Tap to open the row for inline editing of the quantity; void it to remove it (restorable for a few seconds).
struct LedgerEntryRow: View {
    let entry: LogEntry
    let number: Int
    let isEditing: Bool
    let isVoided: Bool
    let onTap: () -> Void
    let onChange: (PortionUnit, Double) -> Void
    let onVoid: () -> Void
    let onRestore: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.healthAccent) private var accent

    private var editable: Bool { entry.food != nil && !entry.isImported }

    private var qty: String {
        if entry.quickAdd != nil { return "Quick" }
        if entry.isImported { return "Health" }
        return LedgerFormat.amount(entry.amount > 0 ? entry.amount : entry.grams, entry.amount > 0 ? entry.unit : .grams)
    }

    private var subtitle: String {
        guard let f = entry.food else { return entry.sourceName }
        let brand = f.brand.isEmpty ? "" : f.brand + " · "
        return brand + (entry.unit == .servings ? f.servingLabel : "\(LedgerFormat.whole(entry.grams)) g")
    }

    var body: some View {
        VStack(spacing: 0) {
            if isVoided { voidedRow } else { mainRow }
            if isEditing && !isVoided, let f = entry.food {
                LedgerQuantityEditor(entry: entry, food: f, onChange: onChange, onVoid: onVoid)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            LedgerRule(dashed: !isEditing)
                .padding(.leading, isEditing ? 0 : Theme.Spacing.screenMargin + 24 * k)
        }
        .background(isEditing ? Theme.Surface.inset : LedgerTheme.panel)
    }

    private var mainRow: some View {
        Button(action: onTap) {
            Group {
                if type.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        nameBlock
                        Text("\(qty) · \(LedgerFormat.whole(entry.nutrition.kcal)) kcal · P \(LedgerFormat.whole(entry.nutrition.protein)) · C \(LedgerFormat.whole(entry.nutrition.carbs)) · F \(LedgerFormat.whole(entry.nutrition.fat))")
                            .font(Theme.Typography.detail).monospacedDigit().foregroundStyle(LedgerTheme.fg)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 0) {
                        Text(String(format: "%02d", number))
                            .font(Theme.Typography.caption).monospacedDigit().foregroundStyle(LedgerTheme.muted)
                            .frame(width: 24 * k, alignment: .leading)
                        nameBlock.frame(maxWidth: .infinity, alignment: .leading)
                        qtyCell
                        LedgerNumbers(n: entry.nutrition)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.screenMargin).padding(.vertical, Theme.Spacing.xs)
            .frame(minHeight: Theme.Spacing.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(editable ? (isEditing ? "Closes the quantity editor" : "Edits the quantity") : "")
    }

    private var nameBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            Text(entry.displayName)
                .font(Theme.Typography.detail.weight(.semibold)).foregroundStyle(LedgerTheme.fg)
                .lineLimit(1)
            if !subtitle.isEmpty {
                Text(subtitle).font(Theme.Typography.caption).foregroundStyle(LedgerTheme.muted).lineLimit(1)
            }
        }
    }

    /// The quantity cell reads as a field: a fill chip when it can be edited, accent-tinted while open.
    private var qtyCell: some View {
        Text(qty)
            .font(LedgerTheme.cell)
            .fontWeight(isEditing ? .semibold : .regular)
            .monospacedDigit()
            .foregroundStyle(isEditing ? accent.color : (editable ? LedgerTheme.fg : LedgerTheme.muted))
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, Theme.Spacing.xxs).padding(.vertical, Theme.Spacing.hairline)
            .background {
                if editable { Theme.Shapes.chip.fill(isEditing ? accent.color.opacity(0.15) : Theme.Surface.fill) }
            }
            .frame(width: LedgerTheme.qtyWidth * k, alignment: .trailing)
    }

    private var voidedRow: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(entry.displayName)
                .font(Theme.Typography.detail).strikethrough().foregroundStyle(LedgerTheme.muted)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            LedgerStamp(text: "Voided", kind: .inverted)
            Button("Restore", action: onRestore).buttonStyle(LedgerButtonStyle())
        }
        .padding(.leading, Theme.Spacing.screenMargin + 24 * k).padding(.trailing, Theme.Spacing.screenMargin).padding(.vertical, Theme.Spacing.xxs)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.displayName), voided")
    }
}

// MARK: inline quantity editor

/// Opens under a row: type the amount, step it, or switch the unit. Changes show in the totals as you go and are saved when the row closes.
struct LedgerQuantityEditor: View {
    let entry: LogEntry
    let food: FoodItem
    let onChange: (PortionUnit, Double) -> Void
    let onVoid: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.healthAccent) private var accent

    private var units: [PortionUnit] {
        FoodRepository.candidate(food).isWeightless ? [.servings] : [.grams, .ounces, .servings]
    }
    private var unit: PortionUnit { entry.amount > 0 ? entry.unit : .grams }
    private var amount: Double { entry.amount > 0 ? entry.amount : entry.grams }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xs) {
                Button { step(up: false) } label: { Image(systemName: "minus").frame(width: 20) }
                    .buttonStyle(LedgerButtonStyle()).accessibilityLabel("Less")
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .font(Theme.Typography.metricSmall)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, Theme.Spacing.sm)
                    .frame(minWidth: 70, minHeight: Theme.Spacing.rowMinHeight)
                    .background(Theme.Surface.fill, in: Theme.Shapes.control)
                    .overlay(Theme.Shapes.control.strokeBorder(focused ? accent.color : Color.clear, lineWidth: 1.5))
                    .accessibilityLabel("Amount in \(unit.label)")
                    .onChange(of: text) { _, t in
                        if let v = Double(t.replacingOccurrences(of: ",", with: ".")), v > 0, abs(v - amount) >= 0.005 { onChange(unit, v) }
                    }
                Button { step(up: true) } label: { Image(systemName: "plus").frame(width: 20) }
                    .buttonStyle(LedgerButtonStyle()).accessibilityLabel("More")
                Spacer(minLength: 0)
            }
            HStack(spacing: Theme.Spacing.xxs) {
                ForEach(units, id: \.self) { u in
                    Button(u == .servings ? "sv" : u.label) { switchUnit(to: u) }
                        .buttonStyle(LedgerButtonStyle(filled: u == unit))
                        .accessibilityLabel(u == .servings ? "Servings" : u == .grams ? "Grams" : "Ounces")
                        .accessibilityAddTraits(u == unit ? .isSelected : [])
                }
                Spacer(minLength: Theme.Spacing.xs)
                Button("Void", action: onVoid).buttonStyle(LedgerButtonStyle())
            }
            if unit == .servings {
                LedgerLabel(text: "1 sv = \(food.servingLabel)", marker: false)
            }
        }
        .padding(.leading, Theme.Spacing.screenMargin + Theme.Spacing.xl).padding(.trailing, Theme.Spacing.screenMargin)
        .padding(.bottom, Theme.Spacing.sm)
        .onAppear { text = LedgerFormat.trim(String(format: "%.2f", amount)) }
    }

    private func step(up: Bool) {
        let s = Portion.step(unit, amount: amount, up: up)
        let next = max(unit == .servings ? 0.25 : 1, amount + (up ? s : -s))
        onChange(unit, next)
        text = LedgerFormat.trim(String(format: "%.2f", next))
    }

    private func switchUnit(to u: PortionUnit) {
        guard u != unit else { return }
        let v = Portion.snapped(grams: entry.grams, to: u, servingGrams: food.servingGrams)
        onChange(u, v)
        text = LedgerFormat.trim(String(format: "%.2f", v))
    }
}

// MARK: footer

/// Pinned at the bottom: the day's total, the target in effect, and what's left, on the same grid.
struct LedgerFooter: View {
    let total: Nutrition
    let target: DailyTarget?
    @ScaledMetric(relativeTo: .subheadline) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    private var goal: Nutrition? {
        target.map { Nutrition(kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat) }
    }
    private var left: Nutrition? {
        goal.map { Nutrition(kcal: $0.kcal - total.kcal, protein: $0.protein - total.protein, carbs: $0.carbs - total.carbs, fat: $0.fat - total.fat) }
    }

    var body: some View {
        VStack(spacing: 0) {
            LedgerRule()
            VStack(spacing: Theme.Spacing.xxs) {
                line("Total", total, emphasis: true)
                if let goal { line("Target", goal, dim: true) }
                if let left { leftLine(left) }
                if let goal, goal.kcal > 0 { bar(total.kcal / goal.kcal).padding(.top, Theme.Spacing.xxs) }
            }
            .padding(.horizontal, Theme.Spacing.screenMargin).padding(.vertical, Theme.Spacing.sm)
        }
        .background(.regularMaterial)
    }

    private func line(_ title: String, _ n: Nutrition, emphasis: Bool = false, dim: Bool = false) -> some View {
        HStack(spacing: 0) {
            Text(title)
                .font(Theme.Typography.detail.weight(.semibold))
                .foregroundStyle(dim ? LedgerTheme.muted : LedgerTheme.fg)
            Spacer(minLength: Theme.Spacing.xxs)
            if type.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                    Text(LedgerFormat.whole(n.kcal)).metricValue(Theme.Typography.metricSmall)
                        .foregroundStyle(dim ? LedgerTheme.muted : LedgerTheme.kcalColor)
                    Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary)
                }
            } else {
                LedgerNumbers(n: n, emphasis: emphasis, dim: dim, tinted: emphasis)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func leftLine(_ n: Nutrition) -> some View {
        HStack(spacing: 0) {
            Text("Left").font(Theme.Typography.detail.weight(.semibold)).foregroundStyle(LedgerTheme.fg)
            if n.kcal < 0 { LedgerStamp(text: "Over", kind: .inverted).padding(.leading, Theme.Spacing.xs) }
            Spacer(minLength: Theme.Spacing.xxs)
            if type.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                    Text(LedgerFormat.signed(n.kcal)).metricValue(Theme.Typography.metricSmall)
                        .foregroundStyle(n.kcal < 0 ? Theme.Palette.caloriesOver : LedgerTheme.fg)
                    Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 0) {
                    signed(n.kcal, LedgerTheme.kcalWidth)
                    signed(n.protein, LedgerTheme.macroWidth)
                    signed(n.carbs, LedgerTheme.macroWidth)
                    signed(n.fat, LedgerTheme.macroWidth)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(n.kcal < 0 ? "Over by \(LedgerFormat.whole(-n.kcal)) calories" : "\(LedgerFormat.whole(n.kcal)) calories left")
    }

    private func signed(_ v: Double, _ w: CGFloat) -> some View {
        Text(LedgerFormat.signed(v))
            .font(LedgerTheme.cell).fontWeight(.semibold).monospacedDigit()
            .foregroundStyle(v < 0 ? Theme.Palette.caloriesOver : LedgerTheme.fg)
            .contentTransition(.numericText())
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: w * k, alignment: .trailing)
    }

    /// Eaten against the target; past the target the bar fills and turns to the over colour.
    private func bar(_ p: Double) -> some View {
        let p = p.isFinite ? p : 0
        let tint = p > 1 ? Theme.Palette.caloriesOver : Theme.Palette.calories
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Palette.calories.opacity(0.22))
                Capsule().fill(tint).frame(width: g.size.width * min(1, max(0, p)))
            }
        }
        .frame(height: 6)
        .animation(Theme.Motion.spring, value: p)
        .accessibilityHidden(true)
    }
}

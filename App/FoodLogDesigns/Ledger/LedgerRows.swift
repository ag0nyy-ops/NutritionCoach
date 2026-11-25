import SwiftUI
import NutritionCore
import NutritionModels

// MARK: grid

/// kcal, P, C, F as fixed-width monospace cells, so every row lines up with the column header.
struct LedgerNumbers: View {
    let n: Nutrition
    var emphasis = false
    var dim = false
    var struck = false
    @ScaledMetric(relativeTo: .footnote) private var k: CGFloat = 1

    var body: some View {
        HStack(spacing: 0) {
            cell(LedgerFormat.whole(n.kcal), LedgerTheme.kcalWidth)
            cell(LedgerFormat.whole(n.protein), LedgerTheme.macroWidth)
            cell(LedgerFormat.whole(n.carbs), LedgerTheme.macroWidth)
            cell(LedgerFormat.whole(n.fat), LedgerTheme.macroWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(LedgerFormat.whole(n.kcal)) calories, \(LedgerFormat.whole(n.protein)) protein, \(LedgerFormat.whole(n.carbs)) carbs, \(LedgerFormat.whole(n.fat)) fat")
    }

    private func cell(_ s: String, _ w: CGFloat) -> some View {
        Text(s)
            .font(LedgerTheme.mono(.footnote, emphasis ? .semibold : .regular))
            .monospacedDigit()
            .strikethrough(struck)
            .foregroundStyle(dim ? LedgerTheme.muted : LedgerTheme.fg)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: w * k, alignment: .trailing)
    }
}

/// The pinned column header: # / ITEM / QTY / KCAL / P / C / F.
struct LedgerColumnHeader: View {
    @ScaledMetric(relativeTo: .footnote) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                head("#").frame(width: 24 * k, alignment: .leading)
                head("Item").frame(maxWidth: .infinity, alignment: .leading)
                if !type.isAccessibilitySize {
                    head("Qty").frame(width: LedgerTheme.qtyWidth * k, alignment: .trailing)
                    head("Kcal").frame(width: LedgerTheme.kcalWidth * k, alignment: .trailing)
                    head("P").frame(width: LedgerTheme.macroWidth * k, alignment: .trailing)
                    head("C").frame(width: LedgerTheme.macroWidth * k, alignment: .trailing)
                    head("F").frame(width: LedgerTheme.macroWidth * k, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            LedgerRule(strong: true)
        }
        .background(LedgerTheme.bg)
        .accessibilityHidden(true)
    }

    private func head(_ s: String) -> some View {
        Text(s.uppercased()).font(LedgerTheme.mono(.caption2, .semibold)).tracking(1.4).foregroundStyle(LedgerTheme.muted)
    }
}

// MARK: day bar

struct LedgerDayBar: View {
    let session: LedgerSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                LedgerLabel(text: "File 02 / Intake ledger")
                Spacer()
                if session.isToday { LedgerStamp(text: "Today") } else { LedgerStamp(text: "Backdated", kind: .dashed) }
            }
            HStack(spacing: 8) {
                Button { session.step(-1) } label: { Image(systemName: "chevron.left").frame(width: 24) }
                    .buttonStyle(LedgerButtonStyle())
                    .accessibilityLabel("Previous day")
                Text(title)
                    .font(LedgerTheme.mono(.title3, .semibold))
                    .tracking(-0.5)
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
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
        .background(LedgerTheme.bg)
        .sensoryFeedback(.selection, trigger: session.day)
    }

    private var title: String {
        session.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()).uppercased()
    }
}

/// The inline note after the log moved itself back to today.
struct LedgerNotice: View {
    let text: String
    let onDismiss: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            LedgerStamp(text: "Reset", kind: .dashed)
            Text(text).font(.footnote).foregroundStyle(LedgerTheme.fg).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) { Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 44, height: 44) }
                .foregroundStyle(LedgerTheme.muted)
                .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 16)
        .background(LedgerTheme.panel)
        .overlay(alignment: .bottom) { LedgerRule() }
    }
}

// MARK: meal section header

struct LedgerMealHeader: View {
    let number: Int
    let meal: Meal
    let count: Int
    let total: Nutrition
    @ScaledMetric(relativeTo: .footnote) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(String(format: "%02d", number))
                    .font(LedgerTheme.mono(.caption, .semibold)).foregroundStyle(LedgerTheme.muted)
                    .frame(width: 24 * k, alignment: .leading)
                Text(meal.rawValue.uppercased())
                    .font(LedgerTheme.mono(.caption, .semibold)).tracking(2).foregroundStyle(LedgerTheme.fg)
                Text(count == 1 ? "  1 ITEM" : "  \(count) ITEMS")
                    .font(LedgerTheme.mono(.caption2)).tracking(1).foregroundStyle(LedgerTheme.muted)
                Spacer(minLength: 4)
                if count > 0 && !type.isAccessibilitySize { LedgerNumbers(n: total, emphasis: true) }
                else if count > 0 { Text("\(LedgerFormat.whole(total.kcal)) KCAL").font(LedgerTheme.mono(.caption, .semibold)).foregroundStyle(LedgerTheme.fg) }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
            LedgerRule(strong: true)
        }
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

    @ScaledMetric(relativeTo: .footnote) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    private var editable: Bool { entry.food != nil && !entry.isImported }

    private var qty: String {
        if entry.quickAdd != nil { return "QUICK" }
        if entry.isImported { return "HEALTH" }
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
        }
        .background(isEditing ? LedgerTheme.panel : LedgerTheme.bg)
    }

    private var mainRow: some View {
        Button(action: onTap) {
            Group {
                if type.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        nameBlock
                        Text("\(qty) · \(LedgerFormat.whole(entry.nutrition.kcal)) kcal · P \(LedgerFormat.whole(entry.nutrition.protein)) · C \(LedgerFormat.whole(entry.nutrition.carbs)) · F \(LedgerFormat.whole(entry.nutrition.fat))")
                            .font(LedgerTheme.mono(.footnote)).foregroundStyle(LedgerTheme.fg)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 0) {
                        Text(String(format: "%02d", number))
                            .font(LedgerTheme.mono(.caption2)).foregroundStyle(LedgerTheme.muted)
                            .frame(width: 24 * k, alignment: .leading)
                        nameBlock.frame(maxWidth: .infinity, alignment: .leading)
                        qtyCell
                        LedgerNumbers(n: entry.nutrition)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(editable ? (isEditing ? "Closes the quantity editor" : "Edits the quantity") : "")
    }

    private var nameBlock: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.displayName)
                .font(LedgerTheme.mono(.footnote, .semibold)).foregroundStyle(LedgerTheme.fg)
                .lineLimit(1)
            if !subtitle.isEmpty {
                Text(subtitle).font(.caption2).foregroundStyle(LedgerTheme.muted).lineLimit(1)
            }
        }
    }

    /// The quantity cell reads as a field: dotted underline when it can be edited, solid when open.
    private var qtyCell: some View {
        Text(qty)
            .font(LedgerTheme.mono(.footnote, isEditing ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(editable ? LedgerTheme.fg : LedgerTheme.muted)
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.bottom, 2)
            .overlay(alignment: .bottom) {
                if editable { LedgerRule(strong: true, dashed: !isEditing).opacity(isEditing ? 0 : 1) }
            }
            .frame(width: LedgerTheme.qtyWidth * k, alignment: .trailing)
    }

    private var voidedRow: some View {
        HStack(spacing: 10) {
            Text(entry.displayName)
                .font(LedgerTheme.mono(.footnote)).strikethrough().foregroundStyle(LedgerTheme.muted)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            LedgerStamp(text: "Void", kind: .inverted)
            Button("Restore", action: onRestore).buttonStyle(LedgerButtonStyle())
        }
        .padding(.leading, 16 + 24 * k).padding(.trailing, 16).padding(.vertical, 4)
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

    private var units: [PortionUnit] {
        FoodRepository.candidate(food).isWeightless ? [.servings] : [.grams, .ounces, .servings]
    }
    private var unit: PortionUnit { entry.amount > 0 ? entry.unit : .grams }
    private var amount: Double { entry.amount > 0 ? entry.amount : entry.grams }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { step(up: false) } label: { Image(systemName: "minus").frame(width: 20) }
                    .buttonStyle(LedgerButtonStyle()).accessibilityLabel("Less")
                TextField("0", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .font(LedgerTheme.mono(.body, .semibold))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 70, minHeight: 44)
                    .overlay(Rectangle().strokeBorder(focused ? LedgerTheme.fg : LedgerTheme.lineStrong, lineWidth: 1))
                    .accessibilityLabel("Amount in \(unit.label)")
                    .onChange(of: text) { _, t in
                        if let v = Double(t.replacingOccurrences(of: ",", with: ".")), v > 0, abs(v - amount) >= 0.005 { onChange(unit, v) }
                    }
                Button { step(up: true) } label: { Image(systemName: "plus").frame(width: 20) }
                    .buttonStyle(LedgerButtonStyle()).accessibilityLabel("More")
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                ForEach(units, id: \.self) { u in
                    Button(u == .servings ? "Sv" : u.label) { switchUnit(to: u) }
                        .buttonStyle(LedgerButtonStyle(filled: u == unit))
                        .accessibilityLabel(u == .servings ? "Servings" : u == .grams ? "Grams" : "Ounces")
                        .accessibilityAddTraits(u == unit ? .isSelected : [])
                }
                Spacer(minLength: 8)
                Button("Void", action: onVoid).buttonStyle(LedgerButtonStyle())
            }
            if unit == .servings {
                LedgerLabel(text: "1 sv = \(food.servingLabel)", marker: false)
            }
        }
        .padding(.leading, 16 + 24).padding(.trailing, 16).padding(.bottom, 12)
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
    @ScaledMetric(relativeTo: .footnote) private var k: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type

    private var goal: Nutrition? {
        target.map { Nutrition(kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat) }
    }
    private var left: Nutrition? {
        goal.map { Nutrition(kcal: $0.kcal - total.kcal, protein: $0.protein - total.protein, carbs: $0.carbs - total.carbs, fat: $0.fat - total.fat) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(LedgerTheme.fg).frame(height: 1)
            VStack(spacing: 4) {
                line("Total", total, emphasis: true)
                if let goal { line("Target", goal, dim: true) }
                if let left { leftLine(left) }
                if let goal, goal.kcal > 0 { bar(total.kcal / goal.kcal).padding(.top, 4) }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(LedgerTheme.bg)
    }

    private func line(_ title: String, _ n: Nutrition, emphasis: Bool = false, dim: Bool = false) -> some View {
        HStack(spacing: 0) {
            Text(title.uppercased())
                .font(LedgerTheme.mono(.caption, .semibold)).tracking(2)
                .foregroundStyle(dim ? LedgerTheme.muted : LedgerTheme.fg)
            Spacer(minLength: 4)
            if type.isAccessibilitySize {
                Text("\(LedgerFormat.whole(n.kcal)) kcal").font(LedgerTheme.mono(.footnote, .semibold)).foregroundStyle(LedgerTheme.fg)
            } else {
                LedgerNumbers(n: n, emphasis: emphasis, dim: dim)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func leftLine(_ n: Nutrition) -> some View {
        HStack(spacing: 0) {
            Text("LEFT").font(LedgerTheme.mono(.caption, .semibold)).tracking(2).foregroundStyle(LedgerTheme.fg)
            if n.kcal < 0 { LedgerStamp(text: "Over", kind: .inverted).padding(.leading, 8) }
            Spacer(minLength: 4)
            if type.isAccessibilitySize {
                Text("\(LedgerFormat.signed(n.kcal)) kcal").font(LedgerTheme.mono(.footnote, .semibold)).foregroundStyle(LedgerTheme.fg)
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
            .font(LedgerTheme.mono(.footnote, .semibold)).monospacedDigit()
            .foregroundStyle(LedgerTheme.fg)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: w * k, alignment: .trailing)
    }

    /// Solid fill = eaten, hairline box = the target; past the target the bar is full and the end is notched.
    private func bar(_ p: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().strokeBorder(LedgerTheme.lineStrong, lineWidth: 1)
                Rectangle().fill(LedgerTheme.fg).frame(width: g.size.width * min(1, max(0, p.isFinite ? p : 0)))
                if p > 1 { Rectangle().fill(LedgerTheme.bg).frame(width: 3).offset(x: g.size.width - 6) }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

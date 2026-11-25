import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Opens under the chips when one is tapped: change the amount, move it to another plate, or take it off. Changes save as you make them.
struct PlateEntryEditor: View {
    let entry: LogEntry
    @Environment(PlatesBoard.self) private var board
    @State private var text = ""
    @State private var unit = PortionUnit.servings
    @State private var nudges = 0
    @FocusState private var typing: Bool

    private var food: FoodItem? { entry.food }
    private var units: [PortionUnit] {
        guard let food else { return [] }
        let c = FoodRepository.candidate(food)
        if c.isWeightless { return [.servings] }
        return c.serving.isPer100g ? [.grams, .ounces] : [.servings, .grams, .ounces]
    }
    private var step: Double { unit == .grams ? 10 : 0.5 }
    private var amount: Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                Text(entry.displayName).font(Theme.Typography.cardTitle).lineLimit(2)
                Spacer(minLength: Theme.Spacing.xs)
                Text(NumFmt.int(entry.nutrition.kcal)).metricValue(Theme.Typography.metricSmall)
                    .animation(Theme.Motion.snappy, value: entry.nutrition.kcal)
                Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary)
            }
            Text(NumFmt.macros(entry.nutrition) + (entry.isImported ? " · from \(entry.sourceName)" : ""))
                .font(Theme.Typography.footnote).monospacedDigit().foregroundStyle(.secondary)

            if food != nil, !entry.isImported { amountRow }
            moveRow
            HStack {
                if !entry.isImported {
                    Button(role: .destructive) { withAnimation(Theme.Motion.snappy) { board.remove(entry) } } label: {
                        Label("Remove", systemImage: "trash").font(Theme.Typography.footnote.weight(.semibold))
                            .frame(minHeight: Theme.Spacing.rowMinHeight)
                    }
                    .buttonStyle(.borderless)
                }
                Spacer()
                Button("Done") { commit(); withAnimation(Theme.Motion.snappy) { board.selected = nil } }
                    .font(Theme.Typography.footnote.weight(.semibold)).buttonStyle(.borderless)
                    .frame(minHeight: Theme.Spacing.rowMinHeight)
            }
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.Surface.inset, in: Theme.Shapes.tile)
        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        .onAppear(perform: load)
        .onChange(of: entry.id) { _, _ in load() }
        .onChange(of: typing) { _, on in if !on { commit() } }
    }

    private var amountRow: some View {
        HStack(spacing: Theme.Spacing.xs) {
            stepButton("minus", "Less") { nudge(-step) }
            TextField("Amount", text: $text)
                .keyboardType(.decimalPad).focused($typing)
                .multilineTextAlignment(.center).font(Theme.Typography.metricSmall.monospacedDigit())
                .frame(width: 72, height: 40).background(Theme.Surface.fill, in: Theme.Shapes.control)
                .accessibilityLabel("Amount in \(unitName(unit))")
            stepButton("plus", "More") { nudge(step) }
            if units.count > 1 {
                Picker("Unit", selection: Binding(get: { unit }, set: { new in convert(from: unit, to: new) })) {
                    ForEach(units, id: \.self) { Text(unitName($0)).tag($0) }
                }
                .pickerStyle(.segmented)
            } else {
                Text(unitName(unit)).font(Theme.Typography.unit).foregroundStyle(.secondary)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: nudges)
    }

    private var moveRow: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text("Move to").font(Theme.Typography.caption).foregroundStyle(.secondary)
            ForEach(Meal.allCases.filter { $0 != entry.meal }, id: \.self) { m in
                Button(m.name) { withAnimation(Theme.Motion.snappy) { board.move(entry, to: m) } }
                    .font(Theme.Typography.caption.weight(.semibold)).buttonStyle(.bordered).controlSize(.small).lineLimit(1)
            }
        }
    }

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.footnote.weight(.bold)).frame(width: 40, height: 40) }
            .buttonStyle(.bordered).buttonBorderShape(.circle).accessibilityLabel(label)
    }

    private func unitName(_ u: PortionUnit) -> String {
        switch u {
        case .grams: "g"
        case .ounces: "oz"
        case .servings: food.map { Serving(label: $0.servingLabel, grams: $0.servingGrams).unit } ?? "serving"
        }
    }

    private func load() {
        unit = units.contains(entry.unit) ? entry.unit : (units.first ?? .grams)
        let a = entry.unit == unit ? (entry.amount > 0 ? entry.amount : entry.grams) : value(grams: entry.grams, in: unit)
        text = NumFmt.amount(a)
    }

    private func value(grams: Double, in u: PortionUnit) -> Double {
        switch u {
        case .grams: grams
        case .ounces: grams / Mass.gramsPerOunce
        case .servings: grams / max(food?.servingGrams ?? 100, 0.0001)
        }
    }

    private func nudge(_ d: Double) {
        let next = max(step, ((amount + d) / step).rounded() * step)
        nudges += 1
        text = NumFmt.amount(next)
        commit()
    }

    /// Unit switched: same food weight, shown in the new unit.
    private func convert(from old: PortionUnit, to new: PortionUnit) {
        guard old != new, let food else { unit = new; return }
        let grams = Portion(old, amount).grams(servingGrams: food.servingGrams)
        let a = value(grams: grams, in: new)
        unit = new
        text = NumFmt.amount(new == .grams ? a.rounded() : (a * 100).rounded() / 100)
        commit()
    }

    private func commit() {
        guard amount > 0, amount != entry.amount || unit != entry.unit else { return }
        board.setAmount(entry, amount: amount, unit: unit)
    }
}

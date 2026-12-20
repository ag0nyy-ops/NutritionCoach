import SwiftUI
import NutritionCore
import HealthDesign

/// The full nutrition panel, like Apple's nutrition view: macros, then carbohydrates, fats, minerals, vitamins and other,
/// each with % daily value bars. A nutrient the food doesn't list says "not listed", never 0.
struct NutrientPanelView: View {
    /// The %DV column grows with the text so "100%" never clips at bigger sizes.
    @ScaledMetric(relativeTo: .body) private var pctWidth: CGFloat = 48
    let macros: Nutrition
    let amounts: NutrientAmounts
    /// Nutrients that only some of the summed foods list (the total is then a lower bound).
    var partial: Set<String> = []
    var showMacros = true
    @State private var showMore = false

    private func tint(_ g: NutrientGroup) -> Color {
        switch g { case .carbs: .carbs; case .fats: .fat; case .minerals: .cyan; case .vitamins: .orange; case .other: .gray }
    }

    var body: some View {
        VStack(spacing: 14) {
            if showMacros { VStack(spacing: 0) {
                header("Macros")
                macroRow("Calories", "\(NumFmt.grouped(macros.kcal)) kcal", .calories)
                macroRow("Protein", NumFmt.g(macros.protein), .protein)
                macroRow("Carbohydrates", NumFmt.g(macros.carbs), .carbs)
                macroRow("Total fat", NumFmt.g(macros.fat), .fat, last: true)
            }
            .panelCard() }
            DisclosureGroup("More Nutrients", isExpanded: $showMore) {
                ForEach(NutrientGroup.allCases, id: \.self) { g in
                    let rows = Nutrient.allCases.filter { $0.group == g }
                    if !rows.isEmpty {
                        VStack(spacing: 0) {
                            header(g.rawValue)
                            ForEach(Array(rows.enumerated()), id: \.element) { i, n in row(n, tint: tint(g), last: i == rows.count - 1) }
                        }
                    }
                }
            }
            .tint(.secondary).padding(.horizontal, 16).padding(.vertical, 12).background(Color.card, in: .rect(cornerRadius: Theme.Radius.card))
            if !partial.isEmpty {
                Text("A “+” means some foods you logged don't list that nutrient, so the real total is higher.")
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
    }

    private func header(_ t: String) -> some View {
        Text(t).font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).padding(.bottom, 2)
    }

    private func macroRow(_ name: String, _ value: String, _ color: Color, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack { Text(name); Spacer(); Text(value).fontWeight(.semibold).foregroundStyle(color).monospacedDigit() }
                .frame(minHeight: 44)
            if !last { Divider() }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ n: Nutrient, tint: Color, last: Bool) -> some View {
        let v = amounts[n.rawValue]
        let pct = NutrientMath.percentDV(n, amounts)
        return VStack(spacing: 0) {
            VStack(spacing: 5) {
                HStack {
                    Text(n.displayName)
                    Spacer()
                    if let v {
                        Text(format(v, n) + (partial.contains(n.rawValue) ? "+" : "")).foregroundStyle(.primary).monospacedDigit()
                        if let pct { Text("\(Int(pct.rounded()))%").foregroundStyle(.secondary).monospacedDigit().frame(minWidth: pctWidth, alignment: .trailing).fixedSize() }
                    } else {
                        Text("not listed").foregroundStyle(.tertiary).italic()
                    }
                }
                .font(.body)
                if let pct { bar(min(pct, 100) / 100, tint) }
            }
            .padding(.vertical, 8)
            if !last { Divider() }
        }
        .opacity(v == nil ? 0.8 : 1)
        .accessibilityElement(children: .combine)
        // VoiceOver read nothing for a listed nutrient: the label was the empty string. Say the name, the amount and the share of the daily value.
        .accessibilityLabel(v == nil ? "\(n.displayName), not listed"
                            : "\(n.displayName), \(format(v ?? 0, n))\(partial.contains(n.rawValue) ? " or more" : "")" + (pct.map { ", \(Int($0.rounded())) percent of daily value" } ?? ""))
    }

    private func bar(_ p: Double, _ color: Color) -> some View { ProgressView(value: p).tint(color) }

    private func format(_ v: Double, _ n: Nutrient) -> String {
        let digits = v >= 100 ? 0 : (v >= 10 ? 1 : 2)
        return v.formatted(.number.precision(.fractionLength(0...digits)).grouping(.automatic)) + " " + n.unit.rawValue
    }
}

private extension View {
    func panelCard() -> some View {
        self.padding(.horizontal, 16).padding(.bottom, 4).frame(maxWidth: .infinity)
            .background(Color.card, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

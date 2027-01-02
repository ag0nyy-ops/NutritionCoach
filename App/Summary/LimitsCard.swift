import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// Summary card: the five nutrients closest to a harmful or effective limit today. Tap it and it opens into every nutrient that has a limit.
struct LimitsCard: View {
    let amounts: NutrientAmounts
    let partial: Set<String>
    let targets: [Nutrient: NutrientTarget]
    @State private var expanded = false

    private var all: [LimitStatus] { LimitWatch.statuses(amounts: amounts, partial: partial, targets: targets, age: EnergyProfile.load()?.age(on: .now)) }
    private var shown: [LimitStatus] { expanded ? all : Array(all.filter { $0.level != .notLogged }.prefix(5)) }
    private var trailing: String {
        let over = all.filter { $0.level == .over }.count, close = all.filter { $0.level == .close }.count
        if all.allSatisfy({ $0.level == .notLogged }) { return "Nothing logged" }
        return over > 0 ? "\(over) over" + (close > 0 ? ", \(close) close" : "") : close > 0 ? "\(close) close" : "All clear"
    }

    var body: some View {
        Button { withAnimation(.snappy) { expanded.toggle() } } label: {
            SummaryCard(title: "Limits", symbol: "exclamationmark.triangle.fill", tint: .orange, trailing: trailing, chevron: false) {
                VStack(alignment: .leading, spacing: 10) {
                    if shown.isEmpty { Text("Log some food and what's close to a limit shows here.").font(.subheadline).foregroundStyle(.secondary) }
                    ForEach(shown) { LimitRow(status: $0) }
                    HStack(spacing: 4) {
                        Text(expanded ? "Show top 5" : "Show all \(all.count)")
                        Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(expanded ? "Shows the top five" : "Shows every limit")
    }
}

private struct LimitRow: View {
    let status: LimitStatus
    private var tint: Color {
        switch status.level { case .over: Theme.Palette.recoveryLow; case .close: Theme.Palette.recoveryStrained; case .fine: Theme.Palette.recoveryReady; case .notLogged: .secondary }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(status.limit.nutrient.displayName).font(.subheadline.weight(status.level >= .close ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 8)
                if let a = status.amount {
                    Text(NutrientFormat.amount(a, status.limit.nutrient.unit) + (status.partial ? "+" : "") + " of " + NutrientFormat.amount(status.limit.ceiling, status.limit.nutrient.unit))
                        .font(.subheadline).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    if !status.word.isEmpty {
                        Text(status.word).font(.caption.weight(.semibold)).foregroundStyle(tint)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(tint.opacity(0.15), in: .capsule)
                    }
                } else {
                    Text("Not logged").font(.subheadline).italic().foregroundStyle(.tertiary)
                }
            }
            if status.amount != nil { ProgressView(value: min(status.fraction, 1)).tint(tint) }
            if let advice = status.advice { Text(advice).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }
}

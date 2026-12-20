import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// What a Summary ring (and the detail screen behind it) shows.
enum RingMetric: String, CaseIterable, Identifiable, Hashable {
    case calories, protein, carbs, fat
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var unit: String { self == .calories ? "kcal" : "g" }
    var color: Color { Macro.allCases.first { $0.name == rawValue }?.color ?? .green }
    func value(_ n: Nutrition) -> Double { switch self { case .calories: n.kcal; case .protein: n.protein; case .carbs: n.carbs; case .fat: n.fat } }
    func target(_ t: DailyTarget?) -> Double? { guard let t else { return nil }; return switch self { case .calories: t.kcal; case .protein: t.protein; case .carbs: t.carbs; case .fat: t.fat } }
    init(_ m: RingMacro) { self = RingMetric(rawValue: m.rawValue)! }
    /// A small symbol at the ring's start (ours, not the Fitness arrows).
    var glyph: String { switch self { case .calories: "flame.fill"; case .protein: "fish.fill"; case .carbs: "leaf.fill"; case .fat: "drop.fill" } }
    var route: SummaryRoute { switch self { case .calories: .calories; case .protein: .protein; case .carbs: .carbs; case .fat: .fat } }
}

extension Macro {
    var name: String { switch self { case .calories: "calories"; case .protein: "protein"; case .carbs: "carbs"; case .fat: "fat" } }
}

/// The Today card: four separate concentric rings on the left (calories outermost, then the macros by their share of the target calories),
/// the matching stats on the right in the same order and colours, laid out like the Fitness app's ring card: the name in the primary colour,
/// the numbers rounded and in the ring's colour. The ring style is `RingStyle.current` (round-capped, gradient rings that lap past 100%).
struct RingsCard: View {
    let eaten: Nutrition
    let target: DailyTarget?
    var onOpen: ((RingMetric) -> Void)? = nil
    /// The empty-state button (no target and nothing logged yet).
    var onLog: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    // The numbers and the rings grow with the text size (they were fixed point sizes, so only the labels grew), and at accessibility sizes the
    // stats go under the rings instead of squeezing beside them.
    @ScaledMetric(relativeTo: .title) private var numberSize: CGFloat = 25
    @ScaledMetric(relativeTo: .subheadline) private var targetSize: CGFloat = 15
    @ScaledMetric(relativeTo: .caption2) private var unitSize: CGFloat = 10
    @ScaledMetric(relativeTo: .title3) private var leftSize: CGFloat = 22
    @ScaledMetric(relativeTo: .largeTitle) private var ringSize: CGFloat = 160

    private var order: [RingMetric] {
        [.calories] + MacroRingOrder.order(protein: target?.protein ?? 0, carbs: target?.carbs ?? 0, fat: target?.fat ?? 0).map(RingMetric.init)
    }

    private var calFraction: Double { fraction(.calories) }
    private var isEmpty: Bool { target == nil && eaten.kcal == 0 }

    var body: some View {
        let left = target.map { $0.kcal - eaten.kcal }
        let over = (left ?? 0) < 0
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .center, spacing: 16)) : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        layout {
            rings(over: over)
            Group {
                if isEmpty { emptyColumn } else {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(order.enumerated()), id: \.element) { i, m in stat(m, over: over).padding(.trailing, i == 0 && onOpen != nil ? 14 : 0) }
                        footer(left: left, over: over)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(.smooth(duration: 0.6), value: order)
        .foodCard(padding: 16)
        .overlay(alignment: .topTrailing) {
            if onOpen != nil { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).padding(14) }
        }
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .onTapGesture { onOpen?(.calories) }
        .sensoryFeedback(trigger: order.filter { fraction($0) >= 1 }.count) { old, new in new > old ? .impact(weight: .light) : nil }          // a ring just crossed 100%
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(onOpen == nil ? [] : .isButton)
        .accessibilityLabel(accessibility(left: left))
    }

    /// Nothing logged and no target yet: say what to do instead of showing a column of zeros.
    private var emptyColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing logged yet").font(.headline)
            Text("Log a meal and the rings fill in. Targets appear once your plan is set.").font(.footnote).foregroundStyle(.secondary)
            if let onLog { Button("Log Food", action: onLog).buttonStyle(.borderedProminent).tint(.actionGreen).controlSize(.regular).padding(.top, 2) }
        }
    }

    // MARK: rings

    private func rings(over: Bool) -> some View {
        let specs = order.map { m in
            RingSpec(id: m.rawValue, fraction: fraction(m), color: m.color, metric: RingColorMetric(rawValue: m.rawValue), glyph: m.glyph)
        }
        return ConcentricRings(rings: specs, size: typeSize.isAccessibilitySize ? min(ringSize, 220) : min(ringSize, 200)) { id in if let m = RingMetric(rawValue: id) { onOpen?(m) } }
    }

    private func fraction(_ m: RingMetric) -> Double {
        guard let t = m.target(target), t > 0 else { return 0 }
        return max(0, m.value(eaten) / t)
    }

    // MARK: stats

    private func stat(_ m: RingMetric, over: Bool) -> some View {
        let color = m.color
        let v = m.value(eaten), t = m.target(target)
        return VStack(alignment: .leading, spacing: 0) {
            Text(m.title).font(.caption.weight(.bold)).foregroundStyle(.primary)
            (Text(NumFmt.grouped(v)).font(.system(size: numberSize, weight: .bold, design: .rounded)).monospacedDigit()
             + Text(t.map { " / \(NumFmt.grouped($0))" } ?? "").font(.system(size: targetSize, weight: .semibold, design: .rounded)).monospacedDigit()
             + Text(" \(m.unit.uppercased())").font(.system(size: unitSize, weight: .bold, design: .rounded))).rolling(v)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.55)
        }
        .foregroundStyle(color)
    }

    @ViewBuilder private func footer(left: Double?, over: Bool) -> some View {
        if let left {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(NumFmt.grouped(abs(left))).font(.system(size: leftSize, weight: .bold, design: .rounded)).monospacedDigit().rolling(left)
                Text(over ? "kcal over" : "kcal left").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            .foregroundStyle(over ? Color(rgb: RingOvershoot.color(for: .calories, progress: calFraction)) : Color.primary)
            .padding(.top, 2)
        } else {
            Text("Set up your plan to see what's left.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func accessibility(left: Double?) -> String {
        var parts = ["Calories, \(NumFmt.grouped(eaten.kcal)) of \(target.map { NumFmt.grouped($0.kcal) } ?? "no target") kcal"]
        if let left { parts.append(left < 0 ? "\(NumFmt.grouped(-left)) over" : "\(NumFmt.grouped(left)) left") }
        for m in order.dropFirst() { parts.append("\(m.title) \(NumFmt.grouped(m.value(eaten))) of \(m.target(target).map { NumFmt.grouped($0) } ?? "no target") grams") }
        return parts.joined(separator: ", ")
    }
}

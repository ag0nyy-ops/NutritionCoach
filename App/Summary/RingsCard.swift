import SwiftUI
import NutritionCore
import NutritionModels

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
    var route: SummaryRoute { switch self { case .calories: .calories; case .protein: .protein; case .carbs: .carbs; case .fat: .fat } }
}

extension Macro {
    var name: String { switch self { case .calories: "calories"; case .protein: "protein"; case .carbs: "carbs"; case .fat: "fat" } }
}

/// The Today card: four separate concentric rings on the left (calories outermost, then the macros by their share of the target calories),
/// the matching stats on the right in the same order and colours. Flat, thin, butt-ended strokes with a gap between rings and no end glyphs:
/// deliberately not Apple's Activity rings. A full ring stays a full ring (no second lap); calories past the target change colour instead.
struct RingsCard: View {
    let eaten: Nutrition
    let target: DailyTarget?
    var onOpen: ((RingMetric) -> Void)? = nil
    /// The empty-state button (no target and nothing logged yet).
    var onLog: (() -> Void)? = nil

    private var order: [RingMetric] {
        [.calories] + MacroRingOrder.order(protein: target?.protein ?? 0, carbs: target?.carbs ?? 0, fat: target?.fat ?? 0).map(RingMetric.init)
    }

    private var isEmpty: Bool { target == nil && eaten.kcal == 0 }

    var body: some View {
        let left = target.map { $0.kcal - eaten.kcal }
        let over = (left ?? 0) < 0
        HStack(alignment: .center, spacing: 16) {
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
        .contentShape(.rect(cornerRadius: 20))
        .onTapGesture { onOpen?(.calories) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(onOpen == nil ? [] : .isButton)
        .accessibilityLabel(accessibility(left: left))
    }

    /// Nothing logged and no target yet: say what to do instead of showing a column of zeros.
    private var emptyColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing logged yet").font(.headline)
            Text("Log a meal and the rings fill in. Targets appear once your plan is set.").font(.footnote).foregroundStyle(.secondary)
            if let onLog { Button("Log Food", action: onLog).buttonStyle(.glassProminent).tint(.actionGreen).controlSize(.regular).padding(.top, 2) }
        }
    }

    // MARK: rings

    private func rings(over: Bool) -> some View {
        let size: CGFloat = 158, line: CGFloat = 12, step: CGFloat = 16          // 12 pt stroke + 4 pt gap
        return ZStack {
            ForEach(Array(order.enumerated()), id: \.element) { index, m in
                let d = size - CGFloat(index) * step * 2
                let color = (m == .calories && over) ? Color.caloriesOver : m.color
                Ring(fraction: fraction(m), color: color, line: line)
                    .frame(width: d - line, height: d - line)
                    .contentShape(Annulus(thickness: step))
                    .onTapGesture { onOpen?(m) }
            }
            Image(systemName: "fork.knife").font(.body.weight(.semibold)).foregroundStyle(.tertiary).allowsHitTesting(false)
        }
        .frame(width: size, height: size)
    }

    private func fraction(_ m: RingMetric) -> Double {
        guard let t = m.target(target), t > 0 else { return 0 }
        return min(1, max(0, m.value(eaten) / t))
    }

    // MARK: stats

    private func stat(_ m: RingMetric, over: Bool) -> some View {
        let color = (m == .calories && over) ? Color.caloriesOver : m.color
        let v = m.value(eaten), t = m.target(target)
        return VStack(alignment: .leading, spacing: 0) {
            Text(m.title).font(.caption.weight(.bold))
            (Text(NumFmt.grouped(v)).font(.system(size: 25, weight: .bold)).monospacedDigit()
             + Text(t.map { " / \(NumFmt.grouped($0))" } ?? "").font(.system(size: 15, weight: .semibold)).monospacedDigit()
             + Text(" \(m.unit.uppercased())").font(.system(size: 10, weight: .bold))).rolling(v)
                .lineLimit(1).minimumScaleFactor(0.55)
        }
        .foregroundStyle(color)
    }

    @ViewBuilder private func footer(left: Double?, over: Bool) -> some View {
        if let left {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(NumFmt.grouped(abs(left))).font(.system(size: 22, weight: .bold)).monospacedDigit().rolling(left)
                Text(over ? "kcal over" : "kcal left").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            .foregroundStyle(over ? Color.caloriesOver : Color.primary)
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

/// One thin ring: a faint track and a flat-ended arc from 12 o'clock. Stops at a full circle.
private struct Ring: View {
    let fraction: Double
    let color: Color
    let line: CGFloat
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.30), lineWidth: line)
            Circle().trim(from: 0, to: fraction).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .butt)).rotationEffect(.degrees(-90))
        }
        .animation(.smooth, value: fraction)
    }
}

/// The tappable band of a ring: its stroke plus half the gap either side, so each ring is its own hit area.
private struct Annulus: Shape {
    let thickness: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        let outer = min(r.width, r.height) / 2 + thickness / 2
        let inner = max(0, min(r.width, r.height) / 2 - thickness / 2)
        let c = CGPoint(x: r.midX, y: r.midY)
        p.addArc(center: c, radius: outer, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
        p.addArc(center: c, radius: inner, startAngle: .zero, endAngle: .degrees(360), clockwise: true)
        return p
    }
}

import SwiftUI
import NutritionCore
import NutritionModels

#if DEBUG
/// MOCK for choosing a style (`-summaryRings gauge|dial|orbit`): one large calories ring and three smaller, separate macro rings.
/// Deliberately unlike Apple's Activity rings: not concentric, not red / green / blue, no thick round-capped bars, no wrap-around on overshoot.
enum RingPalette {
    static let calories = Color(red: 0.10, green: 0.76, blue: 0.72)       // teal
    static let protein = Color(red: 0.62, green: 0.47, blue: 0.98)        // violet
    static let carbs = Color(red: 0.98, green: 0.80, blue: 0.15)          // yellow (carbs stay yellow)
    static let fat = Color(red: 0.98, green: 0.52, blue: 0.38)            // coral
    static let over = Color(red: 0.93, green: 0.33, blue: 0.68)           // calories past the target: magenta, not a celebration
}

enum RingStyleMock: String { case gauge, dial, orbit }

struct RingCardMock: View {
    let style: RingStyleMock
    let eatenActual: Nutrition
    let target: DailyTarget?
    /// `-ringsOver YES`: pretend 1.9x of everything was eaten, to see the overshoot state.
    private var eaten: Nutrition { UserDefaults.standard.bool(forKey: "ringsOver") ? eatenActual.scaled(by: 1.9) : eatenActual }
    init(style: RingStyleMock, eaten: Nutrition, target: DailyTarget?) { self.style = style; self.eatenActual = eaten; self.target = target }

    var body: some View {
        VStack(spacing: 20) {
            caloriesColumn
            HStack(alignment: .top, spacing: 8) {
                macro("Protein", eaten.protein, target?.protein, RingPalette.protein, .protein)
                macro("Carbs", eaten.carbs, target?.carbs, RingPalette.carbs, .carbs)
                macro("Fat", eaten.fat, target?.fat, RingPalette.fat, .fat)
            }
        }
        .foodCard(padding: 20)
    }

    // MARK: calories

    private var caloriesColumn: some View {
        let t = target?.kcal ?? 0
        let left = t - eaten.kcal
        let over = t > 0 && left < 0
        let tint = over ? RingPalette.over : RingPalette.calories
        return NavigationLink(value: SummaryRoute.calories) {
            VStack(spacing: 8) {
                ZStack {
                    RingShape(style: style, fraction: t > 0 ? eaten.kcal / t : 0, color: tint, line: 14, size: 168)
                    VStack(spacing: 0) {
                        Text(NumFmt.grouped(eaten.kcal)).font(.system(size: 38, weight: .semibold)).monospacedDigit().rolling(eaten.kcal)
                        Text(t > 0 ? "of \(NumFmt.grouped(t)) kcal" : "kcal eaten").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 168, height: 168)
                if t > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(NumFmt.grouped(abs(left))).font(.system(size: 30, weight: .bold)).foregroundStyle(tint).monospacedDigit().rolling(left)
                        Text(over ? "kcal over" : "kcal left").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }.buttonStyle(.plain)
    }

    // MARK: macros

    private func macro(_ name: String, _ v: Double, _ t: Double?, _ color: Color, _ route: MacroRingRoute) -> some View {
        NavigationLink(value: SummaryRoute.macros) {
            VStack(spacing: 6) {
                ZStack {
                    RingShape(style: style, fraction: (t ?? 0) > 0 ? v / (t ?? 1) : 0, color: color, line: 8, size: 82)
                    Text((t ?? 0) > 0 ? "\(Int((v / (t ?? 1) * 100).rounded()))%" : "").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(width: 82, height: 82)
                Text(NumFmt.int(v)).font(.system(size: 26, weight: .bold)).foregroundStyle(color).monospacedDigit().rolling(v)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(t.map { "of \(NumFmt.int($0)) g" } ?? "g").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }.buttonStyle(.plain)
    }

    enum MacroRingRoute { case protein, carbs, fat }
}

/// The three looks. All stop at a full ring (a fraction past 1 draws full, never a second lap).
private struct RingShape: View {
    let style: RingStyleMock
    let fraction: Double
    let color: Color
    let line: CGFloat
    let size: CGFloat

    private var f: Double { min(1, max(0, fraction)) }

    var body: some View {
        switch style {
        case .gauge:
            // an open 270 degree gauge, flat ends, gap at the bottom
            ZStack {
                Arc(start: 135, sweep: 270).stroke(color.opacity(0.18), style: StrokeStyle(lineWidth: line, lineCap: .butt))
                Arc(start: 135, sweep: 270 * f).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .butt))
            }
            .padding(line / 2).animation(.smooth, value: f)
        case .dial:
            // a watch-dial of separate ticks
            let n = size > 120 ? 60 : 36
            ZStack {
                ForEach(0..<n, id: \.self) { i in
                    Capsule().fill(Double(i) / Double(n) < f ? color : color.opacity(0.16))
                        .frame(width: size > 120 ? 5 : 3.5, height: line * (size > 120 ? 1.5 : 1.7))
                        .offset(y: -(size / 2 - line))
                        .rotationEffect(.degrees(Double(i) / Double(n) * 360))
                }
            }
            .animation(.smooth, value: f)
        case .orbit:
            // a hairline circle with a progress line and a dot riding on it
            ZStack {
                Circle().stroke(color.opacity(0.18), lineWidth: max(3, line / 3))
                Circle().trim(from: 0, to: f).stroke(color, style: StrokeStyle(lineWidth: max(3, line / 3), lineCap: .butt)).rotationEffect(.degrees(-90))
                Circle().fill(color).frame(width: line * 0.95, height: line * 0.95)
                    .offset(y: -(size - max(3, line / 3)) / 2)
                    .rotationEffect(.degrees(f * 360))
            }
            .padding(line / 2).animation(.smooth, value: f)
        }
    }
}

private struct Arc: Shape {
    var start: Double, sweep: Double
    var animatableData: Double { get { sweep } set { sweep = newValue } }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: r.midX, y: r.midY), radius: min(r.width, r.height) / 2, startAngle: .degrees(start), endAngle: .degrees(start + sweep), clockwise: false)
        return p
    }
}
#endif

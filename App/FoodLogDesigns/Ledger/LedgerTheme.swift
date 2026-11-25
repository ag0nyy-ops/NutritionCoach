import SwiftUI
import NutritionCore

/// The dossier palette and type for the ledger food log (Jay's style sheet: pure black and white, greys mixed from the two,
/// mono labels, hairlines, square corners). Self-contained so this design can live next to the others without sharing a theme.
enum LedgerTheme {
    static let bg = Color(red: 6 / 255, green: 6 / 255, blue: 6 / 255)
    static let fg = Color(red: 236 / 255, green: 236 / 255, blue: 236 / 255)
    /// `fg` p% over `bg` (a straight sRGB mix; close enough to the oklab mix at these two ends of the scale).
    static func mix(_ p: Double) -> Color {
        let v = (6 + (236 - 6) * p) / 255
        return Color(red: v, green: v, blue: v)
    }
    static let panel = mix(0.04)
    static let muted = mix(0.74)
    static let placeholder = mix(0.56)
    static let line = mix(0.13)
    static let lineStrong = mix(0.32)

    // Column widths of the ledger grid (points, scaled with Dynamic Type by the caller).
    static let qtyWidth: CGFloat = 66
    static let kcalWidth: CGFloat = 46
    static let macroWidth: CGFloat = 32

    static func mono(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced, weight: weight)
    }
}

/// Small uppercase mono label with the "■" marker: "■ FILE 02 / INTAKE LEDGER".
struct LedgerLabel: View {
    let text: String
    var marker = true
    var body: some View {
        Text((marker ? "■ " : "") + text.uppercased())
            .font(LedgerTheme.mono(.caption2))
            .tracking(2)
            .foregroundStyle(LedgerTheme.muted)
            .lineLimit(1)
    }
}

/// A rubber stamp: boxed uppercase mono, tilted. Solid = settled, dashed = in progress, inverted = a problem.
struct LedgerStamp: View {
    enum Kind { case solid, dashed, inverted }
    let text: String
    var kind = Kind.solid
    var body: some View {
        Text(text.uppercased())
            .font(LedgerTheme.mono(.caption2, .semibold))
            .tracking(1.6)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .foregroundStyle(kind == .inverted ? LedgerTheme.bg : LedgerTheme.fg)
            .background(kind == .inverted ? LedgerTheme.fg : .clear)
            .overlay(Rectangle().strokeBorder(LedgerTheme.fg, style: StrokeStyle(lineWidth: 1, dash: kind == .dashed ? [3, 2] : [])))
            .rotationEffect(.degrees(-4))
            .accessibilityLabel(text)
    }
}

/// Outlined square button in mono caps; `filled` inverts it.
struct LedgerButtonStyle: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LedgerTheme.mono(.caption, .semibold))
            .tracking(1.4)
            .textCase(.uppercase)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .foregroundStyle(filled != configuration.isPressed ? LedgerTheme.bg : LedgerTheme.fg)
            .background(filled != configuration.isPressed ? LedgerTheme.fg : LedgerTheme.bg)
            .overlay(Rectangle().strokeBorder(LedgerTheme.fg, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

/// A 1px rule.
struct LedgerRule: View {
    var strong = false
    var dashed = false
    var body: some View {
        if dashed {
            Line().stroke(strong ? LedgerTheme.lineStrong : LedgerTheme.line, style: StrokeStyle(lineWidth: 1, dash: [2, 3])).frame(height: 1)
        } else {
            Rectangle().fill(strong ? LedgerTheme.lineStrong : LedgerTheme.line).frame(height: 1)
        }
    }
    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

enum LedgerFormat {
    /// Whole numbers for kcal and macros, the ledger's only precision.
    static func whole(_ v: Double) -> String { v.isFinite ? String(Int(v.rounded())) : "0" }
    /// A signed remainder: "412", "−38".
    static func signed(_ v: Double) -> String {
        let r = v.isFinite ? Int(v.rounded()) : 0
        return r < 0 ? "−\(-r)" : String(r)
    }
    /// An amount as typed, short: "150 g", "6 oz", "1.5 sv", "0.25 sv".
    static func amount(_ amount: Double, _ unit: PortionUnit) -> String {
        let n: String
        switch unit {
        case .grams: n = String(Int(amount.rounded()))
        case .ounces: n = trim(String(format: "%.1f", amount))
        case .servings: n = trim(String(format: "%.2f", amount))
        }
        switch unit {
        case .grams: return "\(n) g"
        case .ounces: return "\(n) oz"
        case .servings: return "\(n) sv"
        }
    }
    /// "1.50" -> "1.5", "2.00" -> "2".
    static func trim(_ s: String) -> String {
        var s = s
        guard s.contains(".") else { return s }
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}

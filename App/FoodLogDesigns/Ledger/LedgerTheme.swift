import SwiftUI
import NutritionCore
import HealthDesign

/// The ledger's colours, column widths and grid type, pointed at the shared health kit so it follows light and dark mode.
enum LedgerTheme {
    static let bg = Theme.Surface.page
    static let fg = Color.primary
    /// Rows and the open editor sit on the card colour, like a grouped list.
    static let panel = Theme.Surface.card
    static let muted = Color(uiColor: .secondaryLabel)
    static let placeholder = Color(uiColor: .tertiaryLabel)
    static let line = Theme.Surface.separator
    static let lineStrong = Theme.Surface.separator

    // Column widths of the ledger grid (points, scaled with Dynamic Type by the caller).
    static let qtyWidth: CGFloat = 66
    static let kcalWidth: CGFloat = 50
    static let macroWidth: CGFloat = 36

    /// Numbers in the grid: the kit's small rounded size, dense enough for six columns.
    static var cell: Font { Theme.Typography.unit }

    /// The colour of each number column, the same as everywhere else in the app.
    static let kcalColor = Theme.Palette.calories
    static let proteinColor = Theme.Palette.protein
    static let carbsColor = Theme.Palette.carbs
    static let fatColor = Theme.Palette.fat
}

/// A small sentence-case label. `marker` makes it an eyebrow (category weight); otherwise it is a plain footnote.
struct LedgerLabel: View {
    let text: String
    var marker = true
    var tint: Color? = nil
    var body: some View {
        Text(text)
            .font(marker ? Theme.Typography.category : Theme.Typography.footnote)
            .foregroundStyle(tint ?? LedgerTheme.muted)
            .lineLimit(1)
    }
}

/// A status badge: a tinted capsule with a coloured label. Solid = settled (accent), dashed = in progress (neutral),
/// inverted = a problem (over / offline / voided).
struct LedgerStamp: View {
    enum Kind { case solid, dashed, inverted }
    let text: String
    var kind = Kind.solid
    @Environment(\.healthAccent) private var accent

    private var tint: Color {
        switch kind {
        case .solid: accent.color
        case .dashed: LedgerTheme.muted
        case .inverted: Theme.Palette.caloriesOver
        }
    }

    var body: some View {
        Text(text)
            .font(Theme.Typography.caption.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, Theme.Spacing.xs).padding(.vertical, Theme.Spacing.hairline)
            .background(kind == .dashed ? Theme.Surface.fill : tint.opacity(0.15), in: Capsule())
            .accessibilityLabel(text)
    }
}

/// A compact rounded button on the fill colour; `filled` puts it on the accent with a white label (selected, or the one jump back).
struct LedgerButtonStyle: ButtonStyle {
    var filled = false
    @Environment(\.healthAccent) private var accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typography.detail.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.sm)
            .frame(minHeight: 36)
            .foregroundStyle(filled ? Color.white : LedgerTheme.fg)
            .background(filled ? accent.color : Theme.Surface.fill, in: Theme.Shapes.control)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .frame(minHeight: Theme.Spacing.rowMinHeight)
            .contentShape(Rectangle())
            .animation(Theme.Motion.snappy, value: configuration.isPressed)
    }
}

/// A separator. `strong` is a full point (section and grid edges), the default a hairline; `dashed` is a quieter hairline
/// between rows of the same meal.
struct LedgerRule: View {
    var strong = false
    var dashed = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        Rectangle()
            .fill(strong ? LedgerTheme.lineStrong : LedgerTheme.line)
            .opacity(dashed ? 0.6 : 1)
            .frame(height: strong ? 1 : 1 / max(scale, 1))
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

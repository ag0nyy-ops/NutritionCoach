import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// The shared tokens for the health apps. HEALTH_APPS.md explains each one; the names here are the ones it uses.

// MARK: raw colour values

/// An sRGB colour as plain numbers (0...1), so widgets, tests and other targets can use the palette without SwiftUI.
public struct ThemeRGB: Sendable, Equatable, Hashable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    /// WCAG relative luminance.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio against another colour (1...21).
    public func contrast(with other: ThemeRGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This colour moved `amount` (0...1) of the way toward `other`.
    public func mixed(with other: ThemeRGB, by amount: Double) -> ThemeRGB {
        ThemeRGB(r + (other.r - r) * amount, g + (other.g - g) * amount, b + (other.b - b) * amount)
    }

    public static let white = ThemeRGB(1, 1, 1)
    public static let black = ThemeRGB(0, 0, 0)
    /// The system dark-mode card colour (#1C1C1E).
    public static let darkCard = ThemeRGB(28.0 / 255, 28.0 / 255, 30.0 / 255)
}

/// A colour with a light-mode and a dark-mode value. The light value is deeper so it still reads as text on white.
public struct ThemePair: Sendable, Equatable, Hashable {
    public var light: ThemeRGB, dark: ThemeRGB
    public init(light: ThemeRGB, dark: ThemeRGB) { self.light = light; self.dark = dark }
    /// One value for both modes.
    public init(_ both: ThemeRGB) { light = both; dark = both }

    /// The value for a mode. With Increase Contrast on, system colours get darker in light mode and brighter in dark mode, so ours follow.
    public func resolved(dark: Bool, highContrast: Bool = false) -> ThemeRGB {
        let c = dark ? self.dark : light
        guard highContrast else { return c }
        return c.mixed(with: dark ? .white : .black, by: dark ? 0.2 : 0.25)
    }
}

extension Color {
    /// A plain sRGB colour.
    public init(_ c: ThemeRGB, opacity: Double = 1) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: opacity) }

    /// A colour that follows light and dark mode.
    public init(_ pair: ThemePair) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            let c = pair.resolved(dark: traits.userInterfaceStyle == .dark, highContrast: traits.accessibilityContrast == .high)
            return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let c = dark ? pair.dark : pair.light
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
        })
        #else
        self.init(pair.dark)
        #endif
    }
}

// MARK: theme

public enum Theme {}

/// The four recovery states, red to green. Always shown with a word, never by colour alone.
public enum RecoveryState: String, CaseIterable, Sendable {
    case low, strained, moderate, ready
    public var title: String {
        switch self { case .low: "Needs rest"; case .strained: "Strained"; case .moderate: "Moderate"; case .ready: "Ready" }
    }
}

extension Theme {
    /// Raw values for every metric colour (light, dark).
    public enum Swatch {
        public static let calories = ThemePair(light: ThemeRGB(0.14, 0.56, 0.26), dark: ThemeRGB(0.188, 0.820, 0.345))
        public static let caloriesOver = ThemePair(light: ThemeRGB(0.78, 0.44, 0.0), dark: ThemeRGB(1.0, 0.62, 0.08))
        public static let protein = ThemePair(light: ThemeRGB(0.0, 0.42, 0.90), dark: ThemeRGB(0.039, 0.518, 1.0))
        public static let carbs = ThemePair(light: ThemeRGB(0.69, 0.52, 0.0), dark: ThemeRGB(1.0, 0.839, 0.039))
        public static let fat = ThemePair(light: ThemeRGB(0.86, 0.30, 0.14), dark: ThemeRGB(1.0, 0.40, 0.24))
        public static let water = ThemePair(light: ThemeRGB(0.0, 0.50, 0.72), dark: ThemeRGB(0.39, 0.82, 1.0))
        public static let caffeine = ThemePair(light: ThemeRGB(0.60, 0.42, 0.24), dark: ThemeRGB(0.80, 0.62, 0.42))
        public static let activity = ThemePair(light: ThemeRGB(0.85, 0.30, 0.05), dark: ThemeRGB(1.0, 0.45, 0.20))
        public static let sleep = ThemePair(light: ThemeRGB(0.35, 0.34, 0.84), dark: ThemeRGB(0.55, 0.54, 1.0))
        public static let recoveryLow = ThemePair(light: ThemeRGB(0.84, 0.17, 0.13), dark: ThemeRGB(1.0, 0.27, 0.23))
        public static let recoveryStrained = ThemePair(light: ThemeRGB(0.80, 0.40, 0.0), dark: ThemeRGB(1.0, 0.62, 0.04))
        public static let recoveryModerate = ThemePair(light: ThemeRGB(0.66, 0.50, 0.0), dark: ThemeRGB(1.0, 0.84, 0.04))
        public static let recoveryReady = ThemePair(light: ThemeRGB(0.14, 0.56, 0.26), dark: ThemeRGB(0.188, 0.820, 0.345))

        /// Every metric swatch, for tests and previews.
        public static let all: [(name: String, pair: ThemePair)] = [
            ("calories", calories), ("caloriesOver", caloriesOver), ("protein", protein), ("carbs", carbs), ("fat", fat),
            ("water", water), ("caffeine", caffeine), ("activity", activity), ("sleep", sleep),
            ("recoveryLow", recoveryLow), ("recoveryStrained", recoveryStrained), ("recoveryModerate", recoveryModerate), ("recoveryReady", recoveryReady),
        ]

        public static func recovery(_ s: RecoveryState) -> ThemePair {
            switch s { case .low: recoveryLow; case .strained: recoveryStrained; case .moderate: recoveryModerate; case .ready: recoveryReady }
        }
    }

    /// Data colours. Same meaning in every app.
    public enum Palette {
        public static let calories = Color(Swatch.calories)
        public static let caloriesOver = Color(Swatch.caloriesOver)
        public static let protein = Color(Swatch.protein)
        public static let carbs = Color(Swatch.carbs)
        public static let fat = Color(Swatch.fat)
        public static let water = Color(Swatch.water)
        public static let caffeine = Color(Swatch.caffeine)
        public static let activity = Color(Swatch.activity)
        public static let sleep = Color(Swatch.sleep)
        public static let recoveryLow = Color(Swatch.recoveryLow)
        public static let recoveryStrained = Color(Swatch.recoveryStrained)
        public static let recoveryModerate = Color(Swatch.recoveryModerate)
        public static let recoveryReady = Color(Swatch.recoveryReady)

        public static func recovery(_ s: RecoveryState) -> Color { Color(Swatch.recovery(s)) }
    }

    /// Backgrounds. System colours, so they follow light, dark and increased contrast.
    public enum Surface {
        #if canImport(UIKit)
        public static let page = Color(uiColor: .systemGroupedBackground)
        public static let card = Color(uiColor: .secondarySystemGroupedBackground)
        public static let inset = Color(uiColor: .tertiarySystemGroupedBackground)
        public static let fill = Color(uiColor: .tertiarySystemFill)
        public static let separator = Color(uiColor: .separator)
        #else
        public static let page = Color(nsColor: .windowBackgroundColor)
        public static let card = Color(nsColor: .controlBackgroundColor)
        public static let inset = Color(nsColor: .underPageBackgroundColor)
        public static let fill = Color(nsColor: .quaternaryLabelColor)
        public static let separator = Color(nsColor: .separatorColor)
        #endif
    }

    /// Dynamic Type styles only. Numbers are SF Pro Rounded.
    public enum Typography {
        public static var metricHero: Font { .system(.largeTitle, design: .rounded, weight: .bold) }
        public static var metricLarge: Font { .system(.title, design: .rounded, weight: .semibold) }
        public static var metric: Font { .system(.title2, design: .rounded, weight: .semibold) }
        public static var metricMedium: Font { .system(.title3, design: .rounded, weight: .semibold) }
        public static var metricSmall: Font { .system(.body, design: .rounded, weight: .semibold) }
        public static var unit: Font { .system(.subheadline, design: .rounded, weight: .medium) }
        public static var sectionTitle: Font { .title2.weight(.bold) }
        public static var cardTitle: Font { .headline }
        public static var category: Font { .subheadline.weight(.semibold) }
        public static var body: Font { .body }
        public static var rowLabel: Font { .body }
        public static var detail: Font { .subheadline }
        public static var footnote: Font { .footnote }
        public static var caption: Font { .caption }
    }

    /// The 4-point spacing scale and the layout numbers built on it.
    public enum Spacing {
        public static let hairline: CGFloat = 2
        public static let xxs: CGFloat = 4
        public static let xs: CGFloat = 8
        public static let sm: CGFloat = 12
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 20
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32

        public static let screenMargin: CGFloat = 16
        public static let cardPadding: CGFloat = 16
        public static let cardGap: CGFloat = 12
        public static let sectionGap: CGFloat = 24
        public static let rowMinHeight: CGFloat = 44
    }

    /// Corner radii. Always continuous corners.
    public enum Radius {
        public static let card: CGFloat = 20
        public static let tile: CGFloat = 14
        public static let control: CGFloat = 12
        public static let chip: CGFloat = 8
        public static let icon: CGFloat = 7
    }

    /// Ready-made shapes for the radii above.
    public enum Shapes {
        public static var card: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card, style: .continuous) }
        public static var tile: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.tile, style: .continuous) }
        public static var control: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.control, style: .continuous) }
        public static var chip: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.chip, style: .continuous) }
    }

    public enum Motion {
        /// Layout changes, cards appearing.
        public static var spring: Animation { .spring(duration: 0.4, bounce: 0.15) }
        /// Toggles, selection, small moves.
        public static var snappy: Animation { .snappy(duration: 0.25) }
        /// Ring fills.
        public static var ringFill: Animation { .spring(duration: 1.0, bounce: 0.18) }
        /// Delay between concentric rings, outer first.
        public static let ringStagger: Double = 0.09
    }

    /// SF Symbols shared by every app.
    public enum Symbol {
        public static let calories = "flame.fill"
        public static let protein = "fish.fill"
        public static let carbs = "leaf.fill"
        public static let fat = "drop.halffull"
        public static let water = "drop.fill"
        public static let caffeine = "cup.and.saucer.fill"
        public static let workout = "figure.strengthtraining.traditional"
        public static let recovery = "heart.fill"
        public static let sleep = "bed.double.fill"
        public static let alarm = "alarm.fill"
        public static let weight = "scalemass.fill"
    }
}

// MARK: app accent

/// Each app's one accent. Set it once at the root with `.healthAccent(_:)`.
public struct HealthAccent: Sendable, Equatable, Hashable {
    public var name: String
    /// Works as a tint in both modes and under a white label.
    public var fill: ThemeRGB
    public var symbol: String
    public init(name: String, fill: ThemeRGB, symbol: String) { self.name = name; self.fill = fill; self.symbol = symbol }

    public var color: Color { Color(fill) }

    public static let nutrition = HealthAccent(name: "Nutrition", fill: ThemeRGB(0.13, 0.60, 0.28), symbol: "fork.knife")
    public static let workout = HealthAccent(name: "Workout", fill: ThemeRGB(0.85, 0.30, 0.05), symbol: "figure.strengthtraining.traditional")
    public static let liquid = HealthAccent(name: "Liquid", fill: ThemeRGB(0.0, 0.45, 0.70), symbol: "drop.fill")
    public static let alarm = HealthAccent(name: "Smart Alarm", fill: ThemeRGB(0.40, 0.38, 0.90), symbol: "alarm.fill")

    public static let all: [HealthAccent] = [.nutrition, .workout, .liquid, .alarm]
}

private struct HealthAccentKey: EnvironmentKey {
    static let defaultValue = HealthAccent.nutrition
}

extension EnvironmentValues {
    /// The app's accent, read by the buttons, rings and empty states.
    public var healthAccent: HealthAccent {
        get { self[HealthAccentKey.self] }
        set { self[HealthAccentKey.self] = newValue }
    }
}

extension View {
    /// Sets the app's accent for everything below: the SwiftUI tint and `\.healthAccent`.
    public func healthAccent(_ accent: HealthAccent) -> some View {
        environment(\.healthAccent, accent).tint(accent.color)
    }
}

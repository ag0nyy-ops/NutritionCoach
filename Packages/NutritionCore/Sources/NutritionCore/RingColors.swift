import Foundation

// Overshoot colours for the Summary rings: how a ring's colour shifts once it passes 100%.
// A pure function of (metric, progress), lerped in OKLab (a perceptual space) so the shift looks even; no ring ever looks at another ring.

public struct RGB: Equatable, Sendable {
    public var r: Double, g: Double, b: Double          // sRGB, 0...1
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
}

public enum OKLab {
    private static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    private static func gamma(_ c: Double) -> Double { let v = max(0, min(1, c)); return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }

    public static func toLab(_ c: RGB) -> (L: Double, a: Double, b: Double) {
        let r = linear(c.r), g = linear(c.g), b = linear(c.b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    public static func fromLab(_ L: Double, _ a: Double, _ b: Double) -> RGB {
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        return RGB(gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                   gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                   gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }

    /// Straight line between two colours in OKLab.
    public static func mix(_ x: RGB, _ y: RGB, t: Double) -> RGB {
        let t = max(0, min(1, t)), p = toLab(x), q = toLab(y)
        return fromLab(p.L + (q.L - p.L) * t, p.a + (q.a - p.a) * t, p.b + (q.b - p.b) * t)
    }

    /// How different two colours look (Euclidean distance in OKLab; about 0.02 is barely visible, 0.1 is clearly different).
    public static func distance(_ x: RGB, _ y: RGB) -> Double {
        let p = toLab(x), q = toLab(y)
        return ((p.L - q.L) * (p.L - q.L) + (p.a - q.a) * (p.a - q.a) + (p.b - q.b) * (p.b - q.b)).squareRoot()
    }
}

public enum RingColorMetric: String, CaseIterable, Sendable { case calories, protein, carbs, fat }

public enum RingOvershoot {
    /// What fat deepens to past 150%. The Ring Preview shows all three; the default is the first.
    public enum FatEnd: String, CaseIterable, Sendable {
        case crimson, maroon, magentaRed
        public var rgb: RGB { switch self { case .crimson: RGB(0.78, 0.10, 0.20); case .maroon: RGB(0.58, 0.08, 0.14); case .magentaRed: RGB(0.86, 0.10, 0.38) } }
    }
    public static let defaultFatEnd = FatEnd.crimson

    // base colours (system green / blue / yellow in dark mode, and our red-orange)
    public static func base(_ m: RingColorMetric) -> RGB {
        switch m { case .calories: RGB(0.188, 0.820, 0.345); case .protein: RGB(0.039, 0.518, 1.0); case .carbs: RGB(1.0, 0.839, 0.039); case .fat: RGB(1.0, 0.40, 0.24) }
    }
    public static let amber = RGB(1.0, 0.62, 0.08)
    public static let mutedRed = RGB(0.78, 0.28, 0.26)
    public static let warmCarbs = RGB(1.0, 0.62, 0.10)

    /// The colour of a ring (and of its laps past the first) at `progress` (1.0 = 100%).
    ///  - calories: green until 100%, then green to amber (100 to 125%) to muted red (125 to 150%), muted red beyond
    ///  - fat: base until 100%, then deepens to `fatEnd` by 150%
    ///  - carbs: flat until 150%, then a warm shift to 200%
    ///  - protein: never shifts
    public static func color(for m: RingColorMetric, progress p: Double, fatEnd: FatEnd = defaultFatEnd) -> RGB {
        let b = base(m)
        switch m {
        case .protein: return b
        case .calories:
            if p <= 1 { return b }
            if p <= 1.25 { return OKLab.mix(b, amber, t: (p - 1) / 0.25) }
            return OKLab.mix(amber, mutedRed, t: (p - 1.25) / 0.25)
        case .fat:
            return p <= 1 ? b : OKLab.mix(b, fatEnd.rgb, t: (p - 1) / 0.5)
        case .carbs:
            return p <= 1.5 ? b : OKLab.mix(b, warmCarbs, t: (p - 1.5) / 0.5)
        }
    }
}

/// Colour-vision-deficiency simulation (Machado, Oliveira and Fernandes 2009, severity 1.0, applied in linear RGB), for the debug preview.
public enum ColorVision: String, CaseIterable, Sendable {
    case normal, protanopia, deuteranopia, tritanopia, achromatopsia

    private static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    private static func gamma(_ c: Double) -> Double { let v = max(0, min(1, c)); return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }

    private var matrix: [[Double]]? {
        switch self {
        case .normal: nil
        case .protanopia: [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]]
        case .deuteranopia: [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]]
        case .tritanopia: [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]]
        case .achromatopsia: [[0.2126, 0.7152, 0.0722], [0.2126, 0.7152, 0.0722], [0.2126, 0.7152, 0.0722]]
        }
    }

    public func apply(_ c: RGB) -> RGB {
        guard let m = matrix else { return c }
        let v = [Self.linear(c.r), Self.linear(c.g), Self.linear(c.b)]
        let o = m.map { row in row[0] * v[0] + row[1] * v[1] + row[2] * v[2] }
        return RGB(Self.gamma(o[0]), Self.gamma(o[1]), Self.gamma(o[2]))
    }
}

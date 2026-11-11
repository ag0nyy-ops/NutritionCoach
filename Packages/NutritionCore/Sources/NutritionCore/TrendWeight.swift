import Foundation

public enum WeightUnit: String, Codable, CaseIterable, Sendable {
    case lb, kg

    public static let kgPerLb = 0.45359237

    /// All storage is in kg; convert only at the UI edge.
    public func fromKg(_ kg: Double) -> Double { self == .kg ? kg : kg / Self.kgPerLb }
    public func toKg(_ value: Double) -> Double { self == .kg ? value : value * Self.kgPerLb }
}

public enum GoalKind: String, Codable, CaseIterable, Sendable {
    case lose, maintain, gain

    public enum Alignment: Sendable { case good, bad, neutral }

    /// Does a trend change (kg) move in the direction of this goal?
    public func alignment(ofChangeKg kg: Double, tolerance: Double = 0.05) -> Alignment {
        switch self {
        case .lose: kg < -tolerance ? .good : kg > tolerance ? .bad : .neutral
        case .gain: kg > tolerance ? .good : kg < -tolerance ? .bad : .neutral
        case .maintain: abs(kg) <= 0.45 ? .good : .bad     // ~1 lb of drift is "maintaining"
        }
    }
}

/// Which weigh-in represents a day when there are several.
public enum DailyPick: String, Codable, CaseIterable, Sendable { case earliest, average, latest }

/// `kg` holds kilograms for weight, but the same smoothing is reused for other series
/// (body-fat %, lean mass), where it's simply "the value".
public struct WeighIn: Sendable, Equatable {
    public var date: Date
    public var kg: Double
    public init(date: Date, kg: Double) { self.date = date; self.kg = kg }
}

public struct TrendPoint: Sendable, Equatable {
    public var day: Date          // start of calendar day
    public var scaleKg: Double?   // the picked raw weigh-in; nil on days without one
    public var trendKg: Double
    public var sigma: Double      // day-to-day noise of the scale around the trend (same units)
    public var trendSigma: Double // how unsure the TREND itself is (much smaller than the scale noise)
    public var isCarried: Bool    // after the last weigh-in: trend held flat, no new information
    public init(day: Date, scaleKg: Double?, trendKg: Double, sigma: Double = 0, trendSigma: Double = 0, isCarried: Bool = false) {
        self.day = day; self.scaleKg = scaleKg; self.trendKg = trendKg
        self.sigma = sigma; self.trendSigma = trendSigma; self.isCarried = isCarried
    }
    /// Half-width of the shaded band: ~95% interval for the trend (not for individual weigh-ins).
    public var band: Double { TrendWeight.bandSigmas * trendSigma }
}

public struct TrendConfig: Sendable, Equatable {
    public var alpha = TrendWeight.defaultAlpha
    public var dailyPick = DailyPick.earliest
    /// Huber-style clamp so a water/sodium spike can't drag the trend.
    public var dampenOutliers = true
    /// Clamp residuals beyond this many sigma.
    public var huberK = 1.5
    /// Noise floor, in the series' own units (kg for weight).
    public var minSigma = 0.3
    /// Where the noise estimate starts (before there's enough data to measure it): ~1 lb of typical scale scatter.
    public var initialSigma = 0.45
    /// The trend starts at the median of this many first weigh-ins.
    public var startCount = 5
    public init(alpha: Double = TrendWeight.defaultAlpha, dailyPick: DailyPick = .earliest,
                dampenOutliers: Bool = true, huberK: Double = 1.5, minSigma: Double = 0.3, initialSigma: Double = 0.45, startCount: Int = 5) {
        self.alpha = alpha; self.dailyPick = dailyPick; self.dampenOutliers = dampenOutliers
        self.huberK = huberK; self.minSigma = minSigma; self.initialSigma = initialSigma; self.startCount = startCount
    }
}

public struct RateEstimate: Sendable, Equatable {
    public var kgPerWeek: Double              // the number to show
    public var trendKgPerWeek: Double         // change of the trend over the window
    public var regressionKgPerWeek: Double?   // straight-line fit of the raw weigh-ins over the same window
    public var regressionSE: Double?          // its standard error, kg/week
    public var pulledToData = false           // the trend's rate disagreed with the data, so it was pulled back
}

public struct TrendChange: Sendable, Equatable {
    public var kg: Double
    public var percent: Double
}

public enum TrendWeight {
    public static let defaultAlpha = 0.1
    public static let bandSigmas = 1.96
    /// Window for "current rate" (header chip, projection, insights): long enough to be stable.
    public static let rateWindow = 14
    /// A weekly rate smaller than this (kg) reads as "steady" everywhere, in either unit.
    public static let steadyKgPerWeek = 0.045
    /// Slope gain relative to the Benedict-Bordner level+slope filter (1.0). Lower = steadier slope, slower to follow a rate
    /// change; higher = quicker but overshoots. Tuned on cut-onset and steady-cut scenarios (see tests).
    static let slopeGain = 0.75
    /// Per-day decay of the learned slope unless fresh weigh-ins keep supporting it. Without this the slope keeps
    /// pushing the trend past the data after a fast drop or a level-off (measured: -1.7 lb / -0.9 lb of overshoot
    /// became -0.4 / -0.2). Costs ~0.7 lb of lag on a perfectly steady cut, which stays inside the dots.
    static let slopeDamping = 0.97
    /// Same-direction outliers in a row before the trend is told a level shift is real and catches up fast.
    static let shiftRunLength = 3
    /// A level shift needs bigger deviations than a spike: on a steady cut the lag makes residuals lean one way,
    /// and 3 in a row beyond 1.5σ happens by chance. Beyond 2.2σ it doesn't.
    static let shiftK = 2.2

    static func median(_ v: [Double]) -> Double {
        let s = v.sorted(), n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    /// Variance of the filtered level relative to the observation noise, for the critically damped
    /// level+slope filter used by `compute` (1.0 when alpha = 1, i.e. no smoothing).
    public static func levelVarianceFactor(alpha a: Double) -> Double {
        let h = a * a / (2 - a)
        return max(1e-6, (2 * a * a + 2 * h - 3 * a * h) / (a * (4 - 2 * a - h)))
    }

    /// Daily trend, one point per calendar day from the first weigh-in through `through` (default: last weigh-in).
    ///
    /// - One weigh-in per day is chosen by `config.dailyPick`.
    /// - **Level + slope smoothing** (Holt / critically damped alpha-beta filter, both gains derived from the single
    ///   `alpha`). A plain EWMA lags a steady cut by slope·(1-α)/α days (≈1.5 lb at 1.2 lb/wk); tracking the slope
    ///   removes that lag.
    /// - **Time-aware**: after a gap of `g` days, alpha_eff = 1 - (1 - alpha)^g.
    /// - **Outliers**: a residual beyond huberK·sigma is clamped, but *only while it is isolated*. If the next weigh-in
    ///   lands on the same side by as much, the shift is real and the trend follows it in full.
    /// - The trend starts at the median of the first few weigh-ins, not the first one.
    /// - Days without a weigh-in interpolate between neighbouring trend values; days after the last weigh-in carry the
    ///   trend flat and are flagged `isCarried`, with a band that widens the longer it has been.
    public static func compute(
        _ weighIns: [WeighIn],
        config: TrendConfig = TrendConfig(),
        through: Date? = nil,
        calendar: Calendar = .current
    ) -> [TrendPoint] {
        guard !weighIns.isEmpty else { return [] }
        let alpha = min(max(config.alpha, 0.01), 1)

        var groups: [Date: [WeighIn]] = [:]
        for w in weighIns { groups[calendar.startOfDay(for: w.date), default: []].append(w) }
        let days = groups.keys.sorted()
        let first = days[0], last = days[days.count - 1]
        let end = max(last, through.map { calendar.startOfDay(for: $0) } ?? last)
        func offset(_ d: Date) -> Int { calendar.dateComponents([.day], from: first, to: d).day ?? 0 }

        let obs: [(off: Int, value: Double)] = days.map { d in
            let g = groups[d]!
            let v: Double
            switch config.dailyPick {
            case .earliest: v = g.min { $0.date < $1.date }!.kg
            case .latest: v = g.max { $0.date < $1.date }!.kg
            case .average: v = g.reduce(0) { $0 + $1.kg } / Double(g.count)
            }
            return (offset(d), v)
        }

        // Starting state from the first weigh-ins, robustly: a Theil-Sen slope shrunk by its signal-to-noise
        // (so a noisy first week can't invent a rate, but a clean steady cut starts with the right slope),
        // and the level as the median of the detrended first few weigh-ins.
        var slope = 0.0
        if config.startCount >= 3, obs.count >= 5 {
            let m = min(obs.count, 10)
            let pairs = (0..<m).flatMap { i in ((i + 1)..<m).map { j in (obs[j].value - obs[i].value) / Double(obs[j].off - obs[i].off) } }
            let ts = median(pairs)
            let line = median((0..<m).map { obs[$0].value - ts * Double(obs[$0].off) })
            let sres = max(1.4826 * median((0..<m).map { abs(obs[$0].value - line - ts * Double(obs[$0].off)) }), 1e-9)
            let meanOff = obs.prefix(m).map { Double($0.off) }.reduce(0, +) / Double(m)
            let sxx = obs.prefix(m).map { pow(Double($0.off) - meanOff, 2) }.reduce(0, +)
            let se = sres / sxx.squareRoot()
            slope = ts * ts / (ts * ts + se * se) * ts
        }
        let head = obs.prefix(max(1, min(config.startCount, obs.count)))
        let start = median(head.map { $0.value - slope * Double($0.off) })
        var sigma = max(config.minSigma, config.initialSigma)
        if head.count >= 3 { sigma = max(sigma, 1.4826 * median(head.map { abs($0.value - start - slope * Double($0.off)) })) }
        var level = start
        var streak = 0, streakSign = 0.0
        var shiftRun = 0, shiftSign = 0.0     // consecutive weigh-ins beyond shiftK·sigma on the same side
        var levels = [start], sigmas = [sigma]
        for i in 1..<max(obs.count, 1) {
            let g = Double(obs[i].off - obs[i - 1].off)
            let phi = slopeDamping
            let predicted = level + slope * phi * (1 - Foundation.pow(phi, g)) / (1 - phi)   // damped multi-day forecast
            let decayedSlope = slope * Foundation.pow(phi, g)
            let r = obs[i].value - predicted
            let c = config.huberK * sigma
            var psi = r
            if config.dampenOutliers, abs(r) > c {
                let sign = r > 0 ? 1.0 : -1.0
                streak = (streak > 0 && sign == streakSign) ? streak + 1 : 1
                streakSign = sign
                if streak == 1 { psi = sign * c }          // isolated so far: clamp. Confirmed: follow.
            } else {
                streak = 0
            }
            if abs(r) > shiftK * sigma {
                let sign = r > 0 ? 1.0 : -1.0
                shiftRun = (shiftRun > 0 && sign == shiftSign) ? shiftRun + 1 : 1
                shiftSign = sign
            } else { shiftRun = 0 }
            var aE = 1 - Foundation.pow(1 - alpha, g)
            // (not during the first weeks: the noise estimate and slope are still settling and would false-trigger)
            if config.dampenOutliers, i >= 14, shiftRun >= shiftRunLength {
                // A real level shift (water drop, diet break): catch the level up fast, but a jump is not a rate,
                // so don't let it into the slope (that is what overshot the data afterwards).
                aE = max(aE, 0.3)
                level = predicted + aE * psi
                slope = 0
            } else {
                let hE = slopeGain * aE * aE / (2 - aE)
                level = predicted + aE * psi
                slope = decayedSlope + hE / g * psi
            }
            // mean-abs-deviation -> sigma is x1.2533; winsorise so one spike barely moves the noise estimate
            sigma = max(config.minSigma, sigma + 0.1 * (min(abs(r), 3 * sigma) * 1.2533 - sigma))
            levels.append(level); sigmas.append(sigma)
        }
        let levelStd = levelVarianceFactor(alpha: alpha).squareRoot()

        var out: [TrendPoint] = []
        let total = offset(end) + 1
        out.reserveCapacity(total)
        var k = 0 // last observation at or before day d
        for d in 0..<total {
            while k + 1 < obs.count, obs[k + 1].off <= d { k += 1 }
            let day = calendar.date(byAdding: .day, value: d, to: first)!
            if obs[k].off == d {
                out.append(TrendPoint(day: day, scaleKg: obs[k].value, trendKg: levels[k], sigma: sigmas[k], trendSigma: sigmas[k] * levelStd))
            } else if k + 1 < obs.count {
                let f = Double(d - obs[k].off) / Double(obs[k + 1].off - obs[k].off)
                let s = sigmas[k] + (sigmas[k + 1] - sigmas[k]) * f
                out.append(TrendPoint(day: day, scaleKg: nil, trendKg: levels[k] + (levels[k + 1] - levels[k]) * f,
                                      sigma: s, trendSigma: s * levelStd))
            } else {
                let stale = Double(d - obs[k].off)
                out.append(TrendPoint(day: day, scaleKg: nil, trendKg: levels[k], sigma: sigmas[k],
                                      trendSigma: sigmas[k] * levelStd * (1 + stale / 7).squareRoot(), isCarried: true))
            }
        }
        return out
    }

    /// The points that rest on actual weigh-ins (drops the carried-forward tail).
    static func observed(_ points: [TrendPoint]) -> [TrendPoint] {
        guard let i = points.lastIndex(where: { !$0.isCarried }) else { return points }
        return Array(points[...i])
    }

    /// Weekly rate from the trend over the last `window` days, sanity-checked against a straight-line fit of the
    /// raw weigh-ins in the same window: if the trend's rate strays further than 1.5 standard errors from the data's,
    /// it is pulled back to that edge. Carried-forward days don't count, so a missed week doesn't read as "slowing down".
    public static func rate(_ points: [TrendPoint], window: Int = rateWindow) -> RateEstimate? {
        let pts = observed(points)
        guard let last = pts.last else { return nil }
        let span = min(window, pts.count - 1)
        guard span >= 3 else { return nil }
        let trendRate = (last.trendKg - pts[pts.count - 1 - span].trendKg) / Double(span) * 7
        var est = RateEstimate(kgPerWeek: trendRate, trendKgPerWeek: trendRate)

        let raw = pts.suffix(span + 1).enumerated().compactMap { i, p in p.scaleKg.map { (Double(i), $0) } }
        if raw.count >= 5 {
            let n = Double(raw.count), mx = raw.map(\.0).reduce(0, +) / n, my = raw.map(\.1).reduce(0, +) / n
            let sxx = raw.map { pow($0.0 - mx, 2) }.reduce(0, +)
            let b1 = raw.map { ($0.0 - mx) * ($0.1 - my) }.reduce(0, +) / sxx
            let sd = (raw.map { pow($0.1 - my - b1 * ($0.0 - mx), 2) }.reduce(0, +) / (n - 2)).squareRoot()
            let se = max(sd, last.sigma * 0.5) / sxx.squareRoot() * 7
            est.regressionKgPerWeek = b1 * 7; est.regressionSE = se
            let lo = b1 * 7 - 1.5 * se, hi = b1 * 7 + 1.5 * se
            if trendRate < lo || trendRate > hi { est.kgPerWeek = min(max(trendRate, lo), hi); est.pulledToData = true }
        }
        return est
    }

    /// Trend change per week (negative = losing). nil until ≥3 days of real weigh-ins exist.
    public static func weeklyRateKg(_ points: [TrendPoint], window: Int = rateWindow) -> Double? {
        rate(points, window: window)?.kgPerWeek
    }

    /// Weekly rate as % of current trend weight.
    public static func weeklyRatePercent(_ points: [TrendPoint], window: Int = rateWindow) -> Double? {
        guard let r = weeklyRateKg(points, window: window), let last = points.last, last.trendKg > 0 else { return nil }
        return r / last.trendKg * 100
    }

    /// Trend change over the last `days` days (nil days = all time). nil if there isn't that much history yet.
    /// Measured from the last day that rests on a weigh-in: carried-forward days after it carry no information, and counting them
    /// shrank the "7-day" window to 6 real days (and to 0 when you hadn't weighed in for a week).
    public static func change(_ points: [TrendPoint], days: Int?) -> TrendChange? {
        let points = observed(points)
        guard let last = points.last, points.count >= 2 else { return nil }
        let base: TrendPoint
        if let days {
            guard points.count > days else { return nil }
            base = points[points.count - 1 - days]
        } else {
            base = points[0]
        }
        guard base.trendKg > 0 else { return nil }
        let d = last.trendKg - base.trendKg
        return TrendChange(kg: d, percent: d / base.trendKg * 100)
    }
}

import Foundation

// Adaptive expenditure (Phase 3).
//
//   expenditure = average daily intake  −  (weight change × energy density ÷ days)
//
// over the last 28 days ending yesterday, using only days that count as "complete". The weight change is the slope of a
// regression through the RAW weigh-ins in the window (outliers dropped), not the end-minus-start of the smoothed trend:
// the trend lags a fast fall, which used to overstate the loss and so the expenditure. The trend is kept for display and as
// a cross-check (if its rate disagrees with the regression by more than 1.5 standard errors, confidence drops one step).
// Nothing here ever looks at Apple Watch active or resting energy.

// MARK: - Profile and seed

public enum BiologicalSex: String, Codable, CaseIterable, Sendable {
    case male, female, unspecified
    public var title: String { switch self { case .male: "Male"; case .female: "Female"; case .unspecified: "Other" } }
}

public enum ActivityLevel: String, Codable, CaseIterable, Sendable {
    case sedentary, light, moderate, active, veryActive
    public var multiplier: Double {
        switch self { case .sedentary: 1.2; case .light: 1.375; case .moderate: 1.55; case .active: 1.725; case .veryActive: 1.9 }
    }
    public var title: String {
        switch self { case .sedentary: "Sedentary"; case .light: "Lightly active"; case .moderate: "Moderately active"; case .active: "Very active"; case .veryActive: "Extremely active" }
    }
    public var detail: String {
        switch self {
        case .sedentary: "Desk job, little exercise"
        case .light: "Light exercise 1–3 days a week"
        case .moderate: "Moderate exercise 3–5 days a week"
        case .active: "Hard exercise 6–7 days a week"
        case .veryActive: "Hard daily exercise plus a physical job"
        }
    }
}

public struct SeedProfile: Sendable, Equatable {
    public var sex: BiologicalSex
    public var birthDate: Date
    public var heightCm: Double
    public var activity: ActivityLevel
    public init(sex: BiologicalSex, birthDate: Date, heightCm: Double, activity: ActivityLevel) {
        self.sex = sex; self.birthDate = birthDate; self.heightCm = heightCm; self.activity = activity
    }
    public func age(on date: Date, calendar: Calendar = .current) -> Double {
        let days = calendar.dateComponents([.day], from: birthDate, to: date).day ?? 0
        return Double(days) / 365.25
    }
}

public enum ExpenditureSeed {
    /// Mifflin–St Jeor resting energy, kcal/day.
    public static func bmr(sex: BiologicalSex, weightKg: Double, heightCm: Double, age: Double) -> Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * age
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        case .unspecified: return base - 78          // the midpoint of the two
        }
    }
    /// The starting estimate: resting energy × the activity multiplier chosen at goal setup.
    public static func kcal(_ p: SeedProfile, weightKg: Double, on date: Date, calendar: Calendar = .current) -> Double {
        bmr(sex: p.sex, weightKg: weightKg, heightCm: p.heightCm, age: p.age(on: date, calendar: calendar)) * p.activity.multiplier
    }
}

// MARK: - Days and completeness

public struct DayIntake: Sendable, Equatable {
    public var day: Date
    public var kcal: Double
    /// The part of `kcal` that came from Apple Health imports (the rest was logged in this app).
    public var importedKcal: Double
    public var entries: Int
    /// The "this day is complete" flag from the Food Log.
    public var markedComplete: Bool
    public init(day: Date, kcal: Double, importedKcal: Double = 0, entries: Int, markedComplete: Bool = false) {
        self.day = day; self.kcal = kcal; self.importedKcal = importedKcal; self.entries = entries; self.markedComplete = markedComplete
    }
    public var importedShare: Double { kcal > 0 ? min(1, importedKcal / kcal) : 0 }
}

public enum DayVerdict: Sendable, Equatable {
    public enum Reason: String, Sendable { case noData, notMarked, tooLow, tooHigh, tooFewEntries, belowUsual
        public var text: String {
            switch self {
            case .noData: "nothing logged"
            case .notMarked: "not marked complete"
            case .tooLow: "calories implausibly low"
            case .tooHigh: "calories implausibly high"
            case .tooFewEntries: "too few foods for a full day"
            case .belowUsual: "far below your usual"
            }
        }
    }
    case complete(imported: Bool)
    case incomplete(Reason)
    public var isComplete: Bool { if case .complete = self { true } else { false } }
}

/// What makes a day count. Two paths:
///  * Logged here: you must mark the day complete (as before), and the total still has to be plausible (500–8,000 kcal),
///    so a day accidentally marked complete with 0 (or a stray snack) is ignored rather than dragging the average down.
///  * Imported from Health (no marking possible): counts only if it looks like a whole day: ≥ 1,000 kcal, ≥ 3 foods,
///    ≤ 8,000 kcal, and at least half of your usual day (the median of your days over 1,000 kcal in the window).
public enum Completeness {
    public static let floorMarked = 500.0
    public static let floorImported = 1000.0
    public static let ceiling = 8000.0
    public static let minImportedEntries = 3
    public static let importedFractionOfUsual = 0.5
    /// A day is "imported" when at least this share of its calories came from Health.
    public static let importedDayShare = 0.9
    /// A day logged here under this share of your usual day looks half-logged: it doesn't count until you say it was the whole day.
    public static let partialShare = 0.6

    /// The calories a past day needs to count by itself: 60% of the median of your full days within four weeks of it, or 1,000 kcal
    /// until there are three of those. `kcalByDay` must not include today.
    public static func partialThreshold(around day: Date, kcalByDay: [Date: Double]) -> Double {
        let near = kcalByDay.filter { abs($0.key.timeIntervalSince(day)) <= 28.5 * 86_400 && $0.value >= floorImported }.map(\.value)
        return near.count >= 3 ? median(near) * partialShare : floorImported
    }

    public static func verdict(_ d: DayIntake?, usualKcal: Double) -> DayVerdict {
        guard let d else { return .incomplete(.noData) }
        if d.markedComplete {
            if d.kcal < floorMarked { return .incomplete(.tooLow) }
            if d.kcal > ceiling { return .incomplete(.tooHigh) }
            return .complete(imported: d.importedShare >= 0.5)
        }
        guard d.kcal > 0 else { return .incomplete(.noData) }
        guard d.importedShare >= importedDayShare else { return .incomplete(.notMarked) }
        if d.kcal < floorImported { return .incomplete(.tooLow) }
        if d.kcal > ceiling { return .incomplete(.tooHigh) }
        if d.entries < minImportedEntries { return .incomplete(.tooFewEntries) }
        if usualKcal > 0, d.kcal < usualKcal * importedFractionOfUsual { return .incomplete(.belowUsual) }
        return .complete(imported: true)
    }

    public static func median(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        let s = xs.sorted(), m = s.count / 2
        return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
    }
}

// MARK: - Body composition (optional)

/// A day with both fat mass and lean mass known, in kg.
public struct BodyCompositionPoint: Sendable, Equatable {
    public var day: Date
    public var fatKg: Double
    public var leanKg: Double
    public init(day: Date, fatKg: Double, leanKg: Double) { self.day = day; self.fatKg = fatKg; self.leanKg = leanKg }
}

// MARK: - Config, input, result

public struct ExpenditureConfig: Sendable, Equatable {
    public var unit = WeightUnit.lb
    public var windowDays = 28
    public var minCompleteDays = 14
    /// EWMA weight of the new estimate against yesterday's smoothed one.
    public var smoothing = 0.3
    /// The smoothed number never moves more than this per day.
    public var maxDailyMove = 75.0
    public var minWeighIns = 4
    public var minWeighInSpanDays = 10
    /// Composition-weighted density only with at least this many readings spanning this many days.
    public var minCompositionPoints = 5
    public var minCompositionSpanDays = 14
    public var minCompositionChangeKg = 0.4
    public var leanKcalPerKg = 1800.0
    public var minKcal = 1000.0
    public var maxKcal = 6500.0
    public init(unit: WeightUnit = .lb) { self.unit = unit }

    /// Flat energy density of body-weight change: 3,500 kcal/lb, or 7,700 kcal/kg for kg users.
    public var flatKcalPerKg: Double { unit == .lb ? 3500 / WeightUnit.kgPerLb : 7700 }
}

public struct ExpenditureInput: Sendable {
    public var days: [DayIntake]
    public var trend: [TrendPoint]
    public var composition: [BodyCompositionPoint]
    public var profile: SeedProfile?
    public init(days: [DayIntake], trend: [TrendPoint], composition: [BodyCompositionPoint] = [], profile: SeedProfile? = nil) {
        self.days = days; self.trend = trend; self.composition = composition; self.profile = profile
    }
}

public enum ConfidenceLevel: Int, Sendable, Comparable {
    case low, medium, high
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var title: String { switch self { case .low: "Low"; case .medium: "Medium"; case .high: "High" } }
}

public struct ConfidenceFactor: Sendable, Equatable {
    public enum Kind: String, Sendable { case completeDays, weighIns, scaleNoise, imported }
    public enum Rating: Int, Sendable { case poor, fair, good }
    public var kind: Kind
    public var rating: Rating
    /// completeDays/weighIns: count · scaleNoise: ± kcal/day of uncertainty · imported: share of counted days, 0...1.
    public var value: Double
}

public struct ExpenditureConfidence: Sendable, Equatable {
    public var level: ConfidenceLevel
    public var score: Double
    public var factors: [ConfidenceFactor]
    /// ± kcal/day from the uncertainty of the weight change (the regression's slope error).
    public var uncertaintyKcal: Double?
    /// Set when the smoothed trend's rate and the regression's rate over the window disagree by more than 1.5 standard errors.
    public var disagreement: RateDisagreement?
}

public struct RateDisagreement: Sendable, Equatable {
    public var regressionKgPerWeek: Double
    public var trendKgPerWeek: Double
    public var standardErrorKgPerWeek: Double
}

public struct ExpenditureResult: Sendable {
    public enum State: Sendable, Equatable {
        /// Fewer than 14 usable days: showing the starting estimate from the profile.
        case seeded
        /// Enough data: blended from the seed toward the data as more days are complete.
        case adaptive
        /// Not enough data and no height/age/sex to seed from.
        case needsProfile
    }
    public struct Row: Sendable, Equatable {
        public var day: Date
        public var intake: DayIntake?
        public var verdict: DayVerdict
        /// Inside the span the weight change was measured over, and complete: it fed the average.
        public var counted: Bool
    }
    public enum DensitySource: Sendable, Equatable { case flat, composition(fatShare: Double) }

    public var state: State
    public var day: Date                    // last day of the window (yesterday)
    public var windowStart: Date
    public var rows: [Row]
    public var completeDays: Int            // counted
    public var importedCompleteDays: Int
    public var weighIns: Int
    public var avgIntake: Double?
    public var trendStartDay: Date?
    public var trendEndDay: Date?
    public var spanDays: Int
    public var trendStartKg: Double?
    public var trendEndKg: Double?
    /// Smoothed-trend end minus start over the span: for display and the cross-check only.
    public var trendChangeKg: Double?
    /// The weight change the estimate uses: the regression slope through raw weigh-ins × span (falls back to the trend change).
    public var changeKg: Double? = nil
    public var regressionKgPerWeek: Double? = nil
    public var regressionStdErrKgPerWeek: Double? = nil
    public var trendKgPerWeek: Double? = nil
    /// Raw weigh-ins in the window the regression used / dropped as outliers.
    public var regressionPoints = 0
    public var regressionDropped = 0
    public var density: Double
    public var densitySource: DensitySource
    /// kcal/day the body's stores changed by (negative while losing); `avgIntake − this` is the raw estimate.
    public var storedKcalPerDay: Double?
    public var raw: Double?
    public var seed: Double?
    public var blendWeight: Double          // 0 = all seed, 1 = all data
    public var target: Double?              // blend of seed and raw, before smoothing
    public var smoothed: Double?
    public var wasClamped: Bool             // the daily-move limit or the plausible range changed the number
    public var confidence: ExpenditureConfidence
    /// Why the data path wasn't used (empty when it was).
    public var shortfalls: [String]
    public var usualKcal: Double

    public var estimate: Double? { smoothed }
}

// MARK: - Engine

public enum ExpenditureEngine {
    /// One day's estimate: the 28 days ending `end`. `previous` is yesterday's smoothed value.
    public static func estimate(
        endingOn end: Date, previous: Double?, input: ExpenditureInput,
        config: ExpenditureConfig = ExpenditureConfig(), calendar: Calendar = .current
    ) -> ExpenditureResult {
        let ctx = Context(input: input, calendar: calendar)
        return estimate(endingOn: end, previous: previous, ctx: ctx, config: config)
    }

    /// Replays the engine day by day so the smoothing chains exactly as it would have live.
    public static func series(
        from first: Date, through last: Date, input: ExpenditureInput,
        config: ExpenditureConfig = ExpenditureConfig(), calendar: Calendar = .current
    ) -> [ExpenditureResult] {
        let ctx = Context(input: input, calendar: calendar)
        var out: [ExpenditureResult] = []
        var prev: Double?
        var d = calendar.startOfDay(for: first)
        let stop = calendar.startOfDay(for: last)
        while d <= stop {
            let r = estimate(endingOn: d, previous: prev, ctx: ctx, config: config)
            if let s = r.smoothed { prev = s; out.append(r) }
            d = calendar.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }

    // Precomputed lookups so a replay isn't quadratic in dictionary building.
    struct Context {
        let input: ExpenditureInput
        let calendar: Calendar
        let days: [Date: DayIntake]
        let trend: [Date: TrendPoint]
        let weighInDays: [Date]
        init(input: ExpenditureInput, calendar: Calendar) {
            self.input = input; self.calendar = calendar
            days = Dictionary(input.days.map { (calendar.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { $1 })
            trend = Dictionary(input.trend.map { (calendar.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { $1 })
            weighInDays = input.trend.filter { $0.scaleKg != nil }.map { calendar.startOfDay(for: $0.day) }.sorted()
        }
    }

    /// Bayesian-style shrinkage of the Mifflin-St Jeor prior: its weight is `max(0, 1 - n_complete / window)`, so the prior fades out linearly
    /// as complete days accumulate and is gone at a full window. blended = wPrior x prior + (1 - wPrior) x observed.
    public static func priorWeight(completeDays n: Int, windowDays: Int = 28) -> Double {
        max(0, 1 - Double(n) / Double(max(1, windowDays)))
    }

    static func estimate(endingOn end: Date, previous: Double?, ctx: Context, config: ExpenditureConfig) -> ExpenditureResult {
        let cal = ctx.calendar
        func shift(_ d: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d)! }
        func between(_ a: Date, _ b: Date) -> Int { cal.dateComponents([.day], from: a, to: b).day ?? 0 }

        let endDay = cal.startOfDay(for: end)
        let windowStart = shift(endDay, -(config.windowDays - 1))
        let dates = (0..<config.windowDays).map { shift(windowStart, $0) }

        // 1. which days count
        let usual = Completeness.median(dates.compactMap { ctx.days[$0] }.map(\.kcal).filter { $0 >= Completeness.floorImported })
        var rows = dates.map { d -> ExpenditureResult.Row in
            let intake = ctx.days[d]
            return .init(day: d, intake: intake, verdict: Completeness.verdict(intake, usualKcal: usual), counted: false)
        }

        // 2. the span the weight change is measured over: from the trend the day before the window to the last real weigh-in.
        //    After the last weigh-in the trend is only carried flat, which would read as "no change", so the span stops there.
        let firstTrend = ctx.input.trend.first.map { cal.startOfDay(for: $0.day) }
        let lastObs = ctx.weighInDays.last { $0 <= endDay }
        var t0: Date?
        if let firstTrend { t0 = max(shift(windowStart, -1), firstTrend) }
        var span = 0
        if let t0, let lastObs { span = between(t0, lastObs) }
        let spanOK = span > 0 && t0 != nil && lastObs != nil
        if spanOK, let t0, let lastObs {
            for i in rows.indices where rows[i].day > t0 && rows[i].day <= lastObs && rows[i].verdict.isComplete { rows[i].counted = true }
        }
        let counted = rows.filter(\.counted)
        let importedCounted = counted.filter { if case .complete(let imp) = $0.verdict { imp } else { false } }.count
        let inWindowWeighIns = ctx.weighInDays.filter { d in
            guard let t0, let lastObs else { return false }
            return d >= max(windowStart, t0) && d <= lastObs
        }
        let weighSpan = (inWindowWeighIns.last.map { l in inWindowWeighIns.first.map { between($0, l) } ?? 0 }) ?? 0
        let avg: Double? = counted.isEmpty ? nil : counted.compactMap { $0.intake?.kcal }.reduce(0, +) / Double(counted.count)

        // 3. is there enough to use the data at all?
        var shortfalls: [String] = []
        if counted.count < config.minCompleteDays { shortfalls.append("\(counted.count) of the \(config.minCompleteDays) complete days needed") }
        if inWindowWeighIns.count < config.minWeighIns { shortfalls.append("\(inWindowWeighIns.count) of the \(config.minWeighIns) weigh-ins needed") }
        if inWindowWeighIns.count >= 1, weighSpan < config.minWeighInSpanDays { shortfalls.append("weigh-ins only span \(weighSpan) of \(config.minWeighInSpanDays) days") }
        if !spanOK { shortfalls.append("no recent weigh-ins") }
        let dataOK = shortfalls.isEmpty

        // 4. the math
        var density = config.flatKcalPerKg
        var source = ExpenditureResult.DensitySource.flat
        var change: Double?, stored: Double?, raw: Double?
        var startKg: Double?, endKg: Double?
        var uncertainty: Double?
        var regSlopePerDay: Double?, regSE: Double?, regUsed = 0, regDropped = 0
        var trendPerDay: Double?
        var disagreement: RateDisagreement?
        if dataOK, let t0, let lastObs, let a = ctx.trend[t0], let b = ctx.trend[lastObs], let avg {
            startKg = a.trendKg; endKg = b.trendKg
            let trendChange = b.trendKg - a.trendKg
            trendPerDay = trendChange / Double(span)
            // the weight change: a regression through the raw weigh-ins in the window (falls back to the trend if it can't be fitted)
            let pts = ctx.input.trend.compactMap { p -> (Double, Double)? in
                let d = cal.startOfDay(for: p.day)
                guard let kg = p.scaleKg, d >= max(windowStart, t0), d <= lastObs else { return nil }
                return (Double(between(t0, d)), kg)
            }
            var d = trendChange
            if let fit = robustSlope(pts) {
                regSlopePerDay = fit.slope; regSE = fit.stdErr; regUsed = fit.used; regDropped = fit.dropped
                d = fit.slope * Double(span)
                let sePerWeek = max(fit.stdErr * 7, minSlopeErrorKgPerWeek)
                if abs(trendPerDay! - fit.slope) * 7 > disagreementSigmas * sePerWeek {
                    disagreement = RateDisagreement(regressionKgPerWeek: fit.slope * 7, trendKgPerWeek: trendPerDay! * 7, standardErrorKgPerWeek: sePerWeek)
                }
            }
            change = d
            if let (dens, fatShare) = compositionDensity(ctx.input.composition, from: t0, to: lastObs, trendChangeKg: d, config: config, cal: cal) {
                density = dens; source = .composition(fatShare: fatShare)
            }
            stored = d * density / Double(span)
            raw = avg - stored!
            uncertainty = regSE.map { $0 * density }
                ?? (a.trendSigma * a.trendSigma + b.trendSigma * b.trendSigma).squareRoot() * density / Double(span)
        }

        // 5. seed, and the blend toward the data
        var seed: Double?
        if let p = ctx.input.profile {
            let weight = (ctx.trend[endDay] ?? ctx.input.trend.last { $0.day <= endDay })?.trendKg
            if let weight { seed = ExpenditureSeed.kcal(p, weightKg: weight, on: endDay, calendar: cal) }
        }
        var w = 0.0
        if raw != nil {
            w = 1 - priorWeight(completeDays: counted.count, windowDays: config.windowDays)
        }
        var target: Double?
        switch (raw, seed) {
        case let (r?, s?): target = (1 - w) * s + w * r
        case let (r?, nil): target = r; w = 1                      // no profile to blend with: the data stands alone
        case let (nil, s?): target = s
        case (nil, nil): target = nil
        }

        // 6. smooth and clamp
        var clamped = false
        var smoothed: Double?
        if var t = target {
            if t < config.minKcal || t > config.maxKcal { t = min(config.maxKcal, max(config.minKcal, t)); clamped = true }
            if let previous {
                let step = config.smoothing * (t - previous)
                let limited = min(config.maxDailyMove, max(-config.maxDailyMove, step))
                if limited != step { clamped = true }
                smoothed = previous + limited
            } else { smoothed = t }
        }

        let state: ExpenditureResult.State = smoothed == nil ? .needsProfile : (raw == nil ? .seeded : .adaptive)
        let conf = confidence(state: state, counted: counted.count, imported: importedCounted, weighIns: inWindowWeighIns.count,
                              uncertainty: uncertainty, disagreement: disagreement, config: config)

        return ExpenditureResult(
            state: state, day: endDay, windowStart: windowStart, rows: rows,
            completeDays: counted.count, importedCompleteDays: importedCounted, weighIns: inWindowWeighIns.count,
            avgIntake: avg, trendStartDay: spanOK ? t0 : nil, trendEndDay: spanOK ? lastObs : nil, spanDays: span,
            trendStartKg: startKg, trendEndKg: endKg, trendChangeKg: trendPerDay.map { $0 * Double(span) }, changeKg: change,
            regressionKgPerWeek: regSlopePerDay.map { $0 * 7 }, regressionStdErrKgPerWeek: regSE.map { $0 * 7 }, trendKgPerWeek: trendPerDay.map { $0 * 7 },
            regressionPoints: regUsed, regressionDropped: regDropped, density: density, densitySource: source,
            storedKcalPerDay: stored, raw: raw, seed: seed, blendWeight: w, target: target, smoothed: smoothed, wasClamped: clamped,
            confidence: conf, shortfalls: dataOK ? [] : shortfalls, usualKcal: usual)
    }

    // MARK: composition-weighted density

    /// If there is enough fat/lean data over the span, the energy density of the change: fatShare × fat + (1 − fatShare) × lean.
    /// Returns nil (so the caller uses the flat density) when the data is thin, the split is ambiguous, the change is tiny, or fat + lean disagrees with the trend weight.
    static func compositionDensity(_ pts: [BodyCompositionPoint], from t0: Date, to t1: Date, trendChangeKg: Double, config: ExpenditureConfig, cal: Calendar) -> (Double, Double)? {
        let inRange = pts.filter { $0.day >= t0 && $0.day <= t1 }.sorted { $0.day < $1.day }
        guard inRange.count >= config.minCompositionPoints,
              let f = inRange.first, let l = inRange.last,
              (cal.dateComponents([.day], from: f.day, to: l.day).day ?? 0) >= config.minCompositionSpanDays else { return nil }
        let span = Double(cal.dateComponents([.day], from: t0, to: t1).day ?? 0)
        let xs = inRange.map { Double(cal.dateComponents([.day], from: t0, to: $0.day).day ?? 0) }
        guard let (sf, sef) = slopeAndError(xs, inRange.map(\.fatKg)), let (sl, sel) = slopeAndError(xs, inRange.map(\.leanKg)) else { return nil }
        let dF = sf * span, dL = sl * span, total = dF + dL
        // scale noise: a body-fat reading is only trusted if the line through the readings is tight enough to say what the change was
        guard sef * span <= max(0.3, 0.5 * abs(dF)), sel * span <= max(0.3, 0.5 * abs(dL)) else { return nil }
        guard abs(total) >= config.minCompositionChangeKg else { return nil }
        // body-fat scales are noisy: if fat + lean doesn't roughly add up to the change the trend weight saw, don't trust the split
        if abs(total - trendChangeKg) > max(0.5, 0.5 * abs(trendChangeKg)) { return nil }
        // fat and lean moving in opposite directions (a recomposition) makes the "share of the change" meaningless
        if dF * dL < 0, min(abs(dF), abs(dL)) > 0.1 * max(abs(dF), abs(dL)) { return nil }
        let share = min(1, max(0.2, dF / total))
        return (share * config.flatKcalPerKg + (1 - share) * config.leanKcalPerKg, share)
    }

    /// Slopes of the trend and of the raw regression that differ by more than this many standard errors lower the confidence.
    static let disagreementSigmas = 1.5
    /// Floor on the standard error (kg/week) so very clean data can't make a trivial gap look significant.
    static let minSlopeErrorKgPerWeek = 0.05

    /// Least-squares slope through the points, refit once without readings more than 3 robust sigmas (1.4826 × MAD) from the line,
    /// so a water or salt spike can't tilt it. Standard error comes from the refit.
    static func robustSlope(_ pts: [(Double, Double)]) -> (slope: Double, stdErr: Double, used: Int, dropped: Int)? {
        let xs = pts.map(\.0), ys = pts.map(\.1)
        guard let (m0, _) = slopeAndError(xs, ys) else { return nil }
        let n = Double(xs.count), mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        let res = zip(xs, ys).map { $1 - (my + m0 * ($0 - mx)) }
        let med = Completeness.median(res)
        let sigma = 1.4826 * Completeness.median(res.map { abs($0 - med) })
        var keep = Array(pts.indices)
        if sigma > 0 { keep = pts.indices.filter { abs(res[$0] - med) <= 3 * sigma } }
        guard keep.count >= 4, keep.count < pts.count, let (m, se) = slopeAndError(keep.map { xs[$0] }, keep.map { ys[$0] }) else {
            guard let (m, se) = slopeAndError(xs, ys) else { return nil }
            return (m, se, pts.count, 0)
        }
        return (m, se, keep.count, pts.count - keep.count)
    }

    /// Least-squares slope and its standard error.
    static func slopeAndError(_ x: [Double], _ y: [Double]) -> (Double, Double)? {
        guard x.count >= 3, let m = slope(x, y) else { return nil }
        let n = Double(x.count), mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        let sxx = x.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        let rss = zip(x, y).reduce(0) { $0 + pow($1.1 - (my + m * ($1.0 - mx)), 2) }
        return (m, (rss / (n - 2) / sxx).squareRoot())
    }

    static func slope(_ x: [Double], _ y: [Double]) -> Double? {
        let n = Double(x.count)
        guard n >= 2 else { return nil }
        let mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        let sxx = zip(x, x).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - mx) }
        guard sxx > 0 else { return nil }
        return zip(x, y).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) } / sxx
    }

    // MARK: confidence

    static func confidence(state: ExpenditureResult.State, counted: Int, imported: Int, weighIns: Int, uncertainty: Double?, disagreement: RateDisagreement? = nil, config: ExpenditureConfig) -> ExpenditureConfidence {
        func rate(_ v: Double, good: Double, fair: Double, lowerIsBetter: Bool = false) -> ConfidenceFactor.Rating {
            if lowerIsBetter { return v <= good ? .good : (v <= fair ? .fair : .poor) }
            return v >= good ? .good : (v >= fair ? .fair : .poor)
        }
        let scale = Double(config.windowDays) / 28
        // imported days are trusted a little less: they carry no "complete" flag from you
        let effective = Double(counted - imported) + 0.8 * Double(imported)
        let importedShare = counted > 0 ? Double(imported) / Double(counted) : 0
        let complete = ConfidenceFactor(kind: .completeDays, rating: rate(effective, good: 22 * scale, fair: 14 * scale), value: Double(counted))
        let weigh = ConfidenceFactor(kind: .weighIns, rating: rate(Double(weighIns), good: 12 * scale, fair: 7 * scale), value: Double(weighIns))
        let noise = ConfidenceFactor(kind: .scaleNoise, rating: uncertainty.map { rate($0, good: 100, fair: 200, lowerIsBetter: true) } ?? .poor, value: uncertainty ?? 0)
        let imp = ConfidenceFactor(kind: .imported, rating: rate(importedShare, good: 0.35, fair: 0.75, lowerIsBetter: true), value: importedShare)
        let factors = [complete, weigh, noise, imp]
        let weights = [0.35, 0.2, 0.3, 0.15]
        let score = zip(factors, weights).reduce(0) { $0 + Double($1.0.rating.rawValue) / 2 * $1.1 }
        var level: ConfidenceLevel = score >= 0.8 ? .high : (score >= 0.5 ? .medium : .low)
        if state != .adaptive { level = .low }
        else {
            if counted < 21 || weighIns < 8 || importedShare > 0.75 { level = min(level, .medium) }
            if counted < config.minCompleteDays + 4 { level = min(level, .medium) }
        }
        if disagreement != nil, let lower = ConfidenceLevel(rawValue: max(0, level.rawValue - 1)) { level = lower }
        return ExpenditureConfidence(level: level, score: score, factors: factors, uncertaintyKcal: uncertainty, disagreement: disagreement)
    }
}

// MARK: - Weekly view of a replayed series (chart)

public struct ExpenditureWeek: Sendable, Equatable {
    public var endDay: Date
    public var expenditure: Double
    /// Average over the complete days in these 7 days; nil if none counted.
    public var intake: Double?
}

public enum ExpenditureWeeks {
    /// 7-day blocks ending at the last result, newest last.
    public static func blocks(_ series: [ExpenditureResult], count: Int, calendar: Calendar = .current) -> [ExpenditureWeek] {
        guard let last = series.last else { return [] }
        let byDay = Dictionary(series.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        var out: [ExpenditureWeek] = []
        for i in 0..<count {
            guard let end = calendar.date(byAdding: .day, value: -7 * i, to: last.day), let r = byDay[end] ?? series.last(where: { $0.day <= end }), let e = r.smoothed else { break }
            let kcals = r.rows.suffix(7).filter { $0.verdict.isComplete }.compactMap { $0.intake?.kcal }
            out.append(ExpenditureWeek(endDay: end, expenditure: e, intake: kcals.isEmpty ? nil : kcals.reduce(0, +) / Double(kcals.count)))
        }
        return out.reversed()
    }
}

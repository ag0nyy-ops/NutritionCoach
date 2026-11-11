import Foundation

public enum GoalProjection: Sendable, Equatable {
    case reached
    case onTrack(date: Date, days: Int)
    case stalled            // not really moving
    case wrongDirection     // moving away from the goal
    case tooFar             // more than ~3 years out
}

public struct Consistency: Sendable, Equatable {
    public var last7: Int       // distinct days with a weigh-in in the last 7 days (incl. today)
    public var current: Int     // consecutive days ending today (or yesterday, if not weighed yet today)
    public var longest: Int     // longest run ever
}

public enum Averages {
    /// Trailing mean of raw weigh-ins over `days` days, for each day that has at least one in its window.
    public static func rolling(_ points: [TrendPoint], days: Int = 7) -> [(day: Date, value: Double)] {
        var out: [(Date, Double)] = []
        for i in points.indices {
            let w = points[max(0, i - days + 1)...i].compactMap(\.scaleKg)
            if !w.isEmpty { out.append((points[i].day, w.reduce(0, +) / Double(w.count))) }
        }
        return out
    }

    /// Mean of raw weigh-ins per calendar week (week start per the calendar).
    public static func weekly(_ points: [TrendPoint], calendar: Calendar = .current) -> [(weekStart: Date, value: Double, n: Int)] {
        var buckets: [Date: [Double]] = [:]
        for p in points {
            guard let v = p.scaleKg, let w = calendar.dateInterval(of: .weekOfYear, for: p.day)?.start else { continue }
            buckets[w, default: []].append(v)
        }
        return buckets.keys.sorted().map { ($0, buckets[$0]!.reduce(0, +) / Double(buckets[$0]!.count), buckets[$0]!.count) }
    }
}

public enum FuzzyDate {
    /// "early Mar" / "mid Mar" / "late Mar" (+ year when it isn't this year).
    public static func phrase(_ date: Date, relativeTo now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let word = c.day! <= 10 ? "early" : c.day! <= 20 ? "mid" : "late"
        var s = "\(word) \(calendar.shortMonthSymbols[c.month! - 1])"
        if c.year != calendar.component(.year, from: now) { s += " \(c.year!)" }
        return s
    }
}

public enum TrendInsights {
    /// Consecutive days (ending today) the trend has stayed within ±`tolerance` of where it is now.
    public static func flatDays(_ points: [TrendPoint], tolerance: Double = 0.15) -> Int {
        let observed = TrendWeight.observed(points)       // carried-forward days are missing data, not "flat"
        guard let last = observed.last else { return 0 }
        var n = 0
        for p in observed.reversed().dropFirst() {
            if abs(p.trendKg - last.trendKg) > tolerance { break }
            n += 1
        }
        return n
    }

    /// Days since the last weigh-in (0 = weighed in today).
    public static func staleDays(_ points: [TrendPoint]) -> Int {
        points.reversed().prefix { $0.isCarried }.count
    }

    public static func consistency(days: [Date], today: Date, calendar: Calendar = .current) -> Consistency {
        let set = Set(days.map { calendar.startOfDay(for: $0) })
        let t = calendar.startOfDay(for: today)
        func ago(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: t)! }
        let last7 = (0..<7).filter { set.contains(ago($0)) }.count
        var current = 0
        var i = set.contains(t) ? 0 : 1
        while set.contains(ago(i)) { current += 1; i += 1 }
        var longest = 0, run = 0
        var prev: Date?
        for d in set.sorted() {
            if let p = prev, calendar.date(byAdding: .day, value: 1, to: p) == d { run += 1 } else { run = 1 }
            longest = max(longest, run); prev = d
        }
        return Consistency(last7: last7, current: current, longest: longest)
    }

    /// When the goal weight is reached if the current weekly rate continues. nil for a maintain goal.
    public static func project(trendKg: Double, goalKg: Double, kind: GoalKind, rateKgPerWeek: Double,
                               today: Date, calendar: Calendar = .current) -> GoalProjection? {
        switch kind {
        case .maintain: return nil
        case .lose where trendKg <= goalKg + 0.05: return .reached
        case .gain where trendKg >= goalKg - 0.05: return .reached
        default: break
        }
        let d = goalKg - trendKg
        guard rateKgPerWeek * d > 0 else { return abs(rateKgPerWeek) < 0.02 ? .stalled : .wrongDirection }
        let rawDays = (d / rateKgPerWeek * 7).rounded(.up)
        guard rawDays.isFinite, rawDays <= 3 * 365 else { return .tooFar }          // a vanishing rate must not overflow Int
        let days = Int(rawDays)
        guard let date = calendar.date(byAdding: .day, value: days, to: today) else { return .tooFar }
        return .onTrack(date: date, days: days)
    }

    /// One plain-English line about where the trend is heading.
    public static func sentence(points: [TrendPoint], goal: (kind: GoalKind, kg: Double)?, unit: WeightUnit,
                                now: Date, calendar: Calendar = .current) -> String {
        guard let last = points.last else { return "Log your first weigh-in to start your trend." }
        func f(_ kg: Double) -> String { String(format: "%.1f", unit.fromKg(kg)) }
        let goalText = goal.map { g -> String in
            let v = f(g.kg)
            return (v.hasSuffix(".0") ? String(v.dropLast(2)) : v) + " \(unit.rawValue)"     // "175 lb", "174.5 lb"
        }

        let stale = staleDays(points)
        if stale >= 3 {
            return "Your last weigh-in was \(stale) days ago. The trend holds at that value until the next one."
        }
        if let goal, goal.kind != .maintain, case .reached? = project(trendKg: last.trendKg, goalKg: goal.kg, kind: goal.kind,
                                                                      rateKgPerWeek: 0, today: now, calendar: calendar) {
            return "You've reached your goal of \(goalText!)."
        }
        guard points.count >= 7, let rate = TrendWeight.weeklyRateKg(points) else {
            return "Keep weighing in. Your trend gets reliable after about a week."
        }
        let flat = flatDays(points)
        if flat >= 7 {
            // the flat check looks at the last `flat` days, the rate at 14: say so when the rate still holds an earlier drop or gain
            return "Trend flat for \(flat) days." + (abs(rate) >= TrendWeight.steadyKgPerWeek ? " The 14-day rate still includes the change before that." : "")
        }
        if abs(rate) < TrendWeight.steadyKgPerWeek { return "Trend is holding steady." }

        var s = "\(rate < 0 ? "Losing" : "Gaining") \(f(abs(rate))) \(unit.rawValue)/wk"
        if let goal, let p = project(trendKg: last.trendKg, goalKg: goal.kg, kind: goal.kind,
                                     rateKgPerWeek: rate, today: now, calendar: calendar) {
            switch p {
            case .onTrack(let date, _): s += ", on pace for \(goalText!) by \(FuzzyDate.phrase(date, relativeTo: now, calendar: calendar))"
            case .wrongDirection: s += ", away from your \(goalText!) goal"
            case .reached, .stalled, .tooFar: break
            }
        }
        return s + "."
    }
}

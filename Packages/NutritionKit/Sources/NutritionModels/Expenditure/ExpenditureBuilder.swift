import Foundation
import NutritionCore

/// Plain values copied out of SwiftData so the engine can run off the main thread.
public struct ExpenditureSource: Sendable {
    public var days: [DayIntake]
    public var weighIns: [WeighIn]
    public var bodyFat: [WeighIn]           // percent, in `kg`
    public var lean: [WeighIn]              // kg
    public var profile: SeedProfile?
    public var trendConfig: TrendConfig
    public var unit: WeightUnit
    public init(days: [DayIntake], weighIns: [WeighIn], bodyFat: [WeighIn], lean: [WeighIn], profile: SeedProfile?, trendConfig: TrendConfig, unit: WeightUnit) {
        self.days = days; self.weighIns = weighIns; self.bodyFat = bodyFat; self.lean = lean; self.profile = profile; self.trendConfig = trendConfig; self.unit = unit
    }
}

public struct ExpenditureSnapshot: Sendable {
    public var series: [ExpenditureResult]
    public var unit: WeightUnit
    public var hasProfile: Bool
    /// The kg trend series through yesterday (what the estimate consumed).
    public var trend: [TrendPoint] = []
    public var latest: ExpenditureResult? { series.last }
    /// Today's smoothed number is yesterday's window; this is the one from 7 days earlier, for "+30 /wk".
    public var weekAgo: ExpenditureResult? {
        guard let l = series.last else { return nil }
        return series.last { $0.day <= (Calendar.current.date(byAdding: .day, value: -7, to: l.day) ?? l.day) }
    }
    public var weeklyChange: Double? {
        guard let a = latest?.smoothed, let b = weekAgo?.smoothed, latest?.day != weekAgo?.day else { return nil }
        return a - b
    }
    public static let empty = ExpenditureSnapshot(series: [], unit: .lb, hasProfile: false, trend: [])
}

public enum ExpenditureBuilder {
    /// Per-day intake from the log. Entries come from Health imports or this app; `markedComplete` is the Food Log's flag.
    public static func dayIntakes(entries: [(day: Date, kcal: Double, imported: Bool)], completeDays: Set<Date>, calendar: Calendar = .current, now: Date = .now) -> [DayIntake] {
        var map: [Date: (kcal: Double, imported: Double, n: Int)] = [:]
        for e in entries {
            let d = calendar.startOfDay(for: e.day)
            var v = map[d] ?? (0, 0, 0)
            v.kcal += e.kcal; v.n += 1; if e.imported { v.imported += e.kcal }
            map[d] = v
        }
        // Stopgap for timezone changes: the flags are normalised with the same calendar as the entries, so a flag stored in another zone
        // still lands on its day. (The full fix is a zone-independent day key; it needs a data migration.)
        let flags = Set(completeDays.map { calendar.startOfDay(for: $0) })
        let all = Set(map.keys).union(flags)
        let today = calendar.startOfDay(for: now)
        let past = map.filter { $0.key < today }.mapValues(\.kcal)
        return all.sorted().map { d in
            let v = map[d] ?? (0, 0, 0)
            // A day completes itself at the end of the day: an earlier day with food logged here counts as marked, unless it looks
            // half-logged next to your usual day (then it waits for you to count it in the Food log). Days that came from Health
            // imports keep their own rules, and the 500–8,000 kcal plausibility check still applies to every marked day.
            let auto = d < today && v.n > 0 && (v.kcal > 0 ? v.imported / v.kcal : 0) < Completeness.importedDayShare
                && v.kcal >= Completeness.partialThreshold(around: d, kcalByDay: past)
            return DayIntake(day: d, kcal: v.kcal, importedKcal: v.imported, entries: v.n, markedComplete: flags.contains(d) || auto)
        }
    }

    /// Fat and lean mass for days with a body-fat reading: fat = trend weight × %, lean = the lean-mass reading that day, else the rest.
    public static func composition(bodyFat: [WeighIn], lean: [WeighIn], trend: [TrendPoint], calendar: Calendar = .current) -> [BodyCompositionPoint] {
        let weightByDay = Dictionary(trend.map { (calendar.startOfDay(for: $0.day), $0.trendKg) }, uniquingKeysWith: { $1 })
        let leanByDay = Dictionary(lean.map { (calendar.startOfDay(for: $0.date), $0.kg) }, uniquingKeysWith: { $1 })
        var out: [Date: BodyCompositionPoint] = [:]
        for bf in bodyFat {
            let d = calendar.startOfDay(for: bf.date)
            guard let w = weightByDay[d], bf.kg > 2, bf.kg < 70 else { continue }
            let fat = w * bf.kg / 100
            out[d] = BodyCompositionPoint(day: d, fatKg: fat, leanKg: leanByDay[d] ?? (w - fat))
        }
        return out.values.sorted { $0.day < $1.day }
    }

    public static func snapshot(_ s: ExpenditureSource, now: Date = .now, calendar: Calendar = .current) -> ExpenditureSnapshot {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let trend = TrendWeight.compute(s.weighIns, config: s.trendConfig, through: yesterday, calendar: calendar)
        let input = ExpenditureInput(days: s.days, trend: trend, composition: composition(bodyFat: s.bodyFat, lean: s.lean, trend: trend, calendar: calendar), profile: s.profile)
        let firstData = ([s.days.first?.day, s.weighIns.first.map { calendar.startOfDay(for: $0.date) }].compactMap { $0 }.min()) ?? yesterday
        let from = max(firstData, calendar.date(byAdding: .day, value: -400, to: yesterday)!)
        let series = ExpenditureEngine.series(from: from, through: yesterday, input: input, config: ExpenditureConfig(unit: s.unit), calendar: calendar)
        return ExpenditureSnapshot(series: series, unit: s.unit, hasProfile: s.profile != nil, trend: trend)
    }
}

import Foundation

// MARK: - Dietary entries

/// One food or drink entry read back from Health, from any writer.
public struct DietaryReading: Hashable, Sendable, Identifiable {
    /// The entry ID when the writer tagged it, otherwise `legacyImportKey`.
    public var id: String
    public var name: String?
    public var date: Date
    public var amounts: [HealthQuantity: Double]
    public var origin: HealthOrigin
    public var source: SampleSource?
    /// `"<bundle ID>|<whole seconds since 1970>"`: the exact key NutritionCoach's importer already stores as `LogEntry.healthKey`,
    /// so switching the importer to HealthSync doesn't import anything twice.
    public var legacyImportKey: String

    public subscript(q: HealthQuantity) -> Double { amounts[q] ?? 0 }

    public var macros: Macros {
        Macros(kcal: self[.dietaryEnergy], protein: self[.protein], carbs: self[.carbohydrates], fat: self[.fat])
    }

    /// Energy, or energy worked out from the macros when the writer left it out.
    public var kcalOrEstimate: Double {
        let kcal = self[.dietaryEnergy]
        return kcal > 0 ? kcal : macros.kcalFromMacros
    }
}

public enum Dedupe {
    /// Groups dietary samples into entries and drops copies.
    ///
    /// - Samples with an entry ID group by writer + ID. If a crash between "delete old copy" and "save new copy" ever leaves two
    ///   copies, each type still counts once.
    /// - Untagged samples group by bundle ID + second, the way NutritionCoach groups imports today (most food apps write a
    ///   food's samples with one timestamp).
    /// - Inside a group each quantity type counts once (the earliest sample, ties broken by ID, so the result is stable).
    public static func dietaryEntries(_ samples: [QuantitySample]) -> [DietaryReading] {
        var groups: [String: [QuantitySample]] = [:]
        var order: [String] = []
        for s in samples {
            let origin = s.origin
            let key: String
            if let id = s.entryID {
                key = "id|\(origin.app?.rawValue ?? s.source?.bundleID ?? "?")|\(id)"
            } else {
                key = "t|" + legacyKey(s)
            }
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(s)
        }
        return order.compactMap { key -> DietaryReading? in
            guard let members = groups[key], !members.isEmpty else { return nil }
            let sorted = members.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
            let first = sorted[0]
            var amounts: [HealthQuantity: Double] = [:]
            for s in sorted where amounts[s.quantity] == nil { amounts[s.quantity] = s.value }
            let name = sorted.lazy.compactMap { $0.metadata[HealthSyncKey.foodName] }.first { !$0.isEmpty }
            return DietaryReading(id: first.entryID ?? legacyKey(first), name: name, date: first.start, amounts: amounts,
                                  origin: first.origin, source: first.source, legacyImportKey: legacyKey(first))
        }
        .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    static func legacyKey(_ s: QuantitySample) -> String {
        "\(s.source?.bundleID ?? "")|\(Int(s.start.timeIntervalSince1970))"
    }

    /// One sample per entry and type, for totals. Untagged samples all count (there is nothing to tell copies apart by).
    public static func uniqueByEntry(_ samples: [QuantitySample]) -> [QuantitySample] {
        var seen = Set<String>()
        return samples.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }.filter { s in
            guard let id = s.entryID else { return true }
            let key = "\(s.origin.app?.rawValue ?? s.source?.bundleID ?? "?")|\(id)|\(s.quantity.identifier)"
            return seen.insert(key).inserted
        }
    }

    /// Workouts with the same entry ID count once (the newest copy).
    public static func uniqueWorkouts(_ workouts: [WorkoutSample]) -> [WorkoutSample] {
        var seen = Set<String>()
        return workouts.sorted { ($0.start, $0.id.uuidString) > ($1.start, $1.id.uuidString) }.filter { w in
            guard let id = w.entryID else { return true }
            return seen.insert("\(w.origin.app?.rawValue ?? "?")|\(id)").inserted
        }
        .sorted { $0.start < $1.start }
    }
}

// MARK: - Sleep

/// One night, merged across every source that wrote it.
public struct SleepSummary: Hashable, Sendable {
    /// First and last moment of any in-bed or asleep sample.
    public var start: Date
    public var end: Date
    /// Time asleep, with overlapping samples from different sources (iPhone + Watch, or two apps) counted once.
    public var asleep: TimeInterval
    public var inBed: TimeInterval
    /// Stage totals from the one source with the most staged sleep (usually the Watch). Zero when nothing staged the night.
    public var core: TimeInterval
    public var deep: TimeInterval
    public var rem: TimeInterval
    public var awake: TimeInterval
    /// Who the stage totals came from.
    public var stageSource: SampleSource?

    public var asleepHours: Double { asleep / 3600 }
    public var hasStages: Bool { core + deep + rem > 0 }
}

public enum SleepMath {
    /// Total length of a set of intervals, overlaps counted once.
    public static func unionLength(_ intervals: [(Date, Date)]) -> TimeInterval {
        let sorted = intervals.filter { $0.1 > $0.0 }.sorted { $0.0 < $1.0 }
        guard var current = sorted.first else { return 0 }
        var total: TimeInterval = 0
        for next in sorted.dropFirst() {
            if next.0 <= current.1 {
                current.1 = max(current.1, next.1)
            } else {
                total += current.1.timeIntervalSince(current.0)
                current = next
            }
        }
        return total + current.1.timeIntervalSince(current.0)
    }

    /// Summarizes the samples of one night. Returns nil when less than `minimumAsleep` was asleep (default 30 minutes),
    /// the same cut-off the workout app uses so a nap or a stray sample doesn't read as a night.
    public static func summary(_ samples: [SleepSample], minimumAsleep: TimeInterval = 30 * 60) -> SleepSummary? {
        guard !samples.isEmpty else { return nil }
        let asleepIntervals = samples.filter { $0.stage.isAsleep }.map { ($0.start, $0.end) }
        let asleep = unionLength(asleepIntervals)
        guard asleep >= minimumAsleep else { return nil }
        let inBed = unionLength(samples.filter { $0.stage == .inBed || $0.stage.isAsleep }.map { ($0.start, $0.end) })

        // Stages: never add two trackers' stages together. Take the source that staged the most.
        let staged = Dictionary(grouping: samples.filter { $0.stage.isStaged || $0.stage == .awake }) { $0.source?.bundleID ?? "" }
        let best = staged.max { a, b in
            let la = a.value.filter(\.stage.isStaged).reduce(0) { $0 + $1.duration }
            let lb = b.value.filter(\.stage.isStaged).reduce(0) { $0 + $1.duration }
            return (la, b.key) < (lb, a.key)      // ties: the alphabetically first bundle ID wins, so the pick is stable
        }
        func total(_ stage: SleepStage) -> TimeInterval {
            guard let best else { return 0 }
            return unionLength(best.value.filter { $0.stage == stage }.map { ($0.start, $0.end) })
        }
        let core = total(.asleepCore), deep = total(.asleepDeep), rem = total(.asleepREM)
        let hasStages = core + deep + rem > 0
        return SleepSummary(
            start: samples.map(\.start).min()!,
            end: samples.map(\.end).max()!,
            asleep: asleep, inBed: inBed,
            core: core, deep: deep, rem: rem, awake: hasStages ? total(.awake) : 0,
            stageSource: hasStages ? best?.value.first?.source : nil
        )
    }

    /// The window a "last night" read looks at: 6 pm the evening before `morning`'s day, to noon on it (or `morning`, if earlier).
    public static func nightWindow(endingOn morning: Date, calendar: Calendar = .current) -> DateInterval {
        let day = calendar.startOfDay(for: morning)
        let start = calendar.date(byAdding: .hour, value: -6, to: day) ?? day.addingTimeInterval(-6 * 3600)
        let noon = calendar.date(byAdding: .hour, value: 12, to: day) ?? day.addingTimeInterval(12 * 3600)
        return DateInterval(start: start, end: max(start, min(noon, morning)))
    }
}

// MARK: - Days

public enum DayMath {
    public static func day(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    /// The last `days` calendar days ending with the day of `end`, as one interval (start of the first day to end of the last).
    public static func lastDays(_ days: Int, endingOn end: Date, calendar: Calendar = .current) -> DateInterval {
        let last = day(containing: end, calendar: calendar)
        let start = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: last.start) ?? last.start
        return DateInterval(start: start, end: last.end)
    }

    /// One value per day that has samples, oldest first: the sum for cumulative types, the mean for discrete ones.
    public static func daily(_ samples: [QuantitySample], quantity: HealthQuantity, calendar: Calendar = .current) -> [DayValue] {
        let byDay = Dictionary(grouping: samples.filter { $0.quantity == quantity }) { calendar.startOfDay(for: $0.start) }
        return byDay.keys.sorted().map { day in
            let values = byDay[day]!.map(\.value)
            let sum = values.reduce(0, +)
            return DayValue(day: day, value: quantity.isCumulative ? sum : sum / Double(values.count))
        }
    }

    /// Half-open check matching HealthKit's sample predicates: a sample is in the range if it starts before the end and ends at or after the start.
    public static func overlaps(start: Date, end: Date, range: DateInterval?) -> Bool {
        guard let range else { return true }
        return start < range.end && end >= range.start
    }
}

import Foundation

// Diet phases: cut → maintain → lean bulk blocks with dates. Targets switch at each boundary.

public enum PhaseKind: String, Codable, CaseIterable, Sendable {
    case cut, maintain, leanBulk
    public var title: String { switch self { case .cut: "Cut"; case .maintain: "Maintain"; case .leanBulk: "Lean Bulk" } }
    public var goalKind: GoalKind { switch self { case .cut: .lose; case .maintain: .maintain; case .leanBulk: .gain } }
    /// Suggested starting rates, kg/week (≈ −1.0 lb, 0, +0.25 lb).
    public var defaultRateKgPerWeek: Double { switch self { case .cut: -0.45; case .maintain: 0; case .leanBulk: 0.11 } }
}

public struct DietPhase: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var kind: PhaseKind
    public var start: Date
    public var weeks: Int
    /// Signed kg/week; the planner still caps it at 1.0% (cut) / 0.5% (bulk) of body weight and at the calorie floor.
    public var rateKgPerWeek: Double
    /// The phase ends early (weight holds) once the projected weight reaches this.
    public var goalKg: Double?
    public init(kind: PhaseKind, start: Date, weeks: Int, rateKgPerWeek: Double? = nil, goalKg: Double? = nil) {
        self.kind = kind; self.start = start; self.weeks = weeks
        self.rateKgPerWeek = rateKgPerWeek ?? kind.defaultRateKgPerWeek; self.goalKg = goalKg
    }
    /// Last day of the phase (inclusive).
    public func end(calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: weeks * 7 - 1, to: calendar.startOfDay(for: start))!
    }
}

public struct WeightPoint: Sendable, Equatable { public var day: Date; public var kg: Double }

/// What the phase bookkeeping should do today.
public enum PhaseTransition: Equatable, Sendable {
    case none
    /// A phase is in force that hasn't written its targets yet.
    case start(DietPhase)
    /// A phase was applied earlier but none is in force now (it ended, was deleted or moved): the goal's own plan resumes.
    case ended
}

public enum PhasePlan {
    /// `lastApplied` is the id of the last phase whose targets were written ("" or nil = none pending).
    public static func transition(_ phases: [DietPhase], lastApplied: String?, on day: Date, calendar: Calendar = .current) -> PhaseTransition {
        if let p = active(phases, on: day, calendar: calendar) { return lastApplied == p.id.uuidString ? .none : .start(p) }
        if let l = lastApplied, !l.isEmpty { return .ended }
        return .none
    }

    /// Does saving this edit change what today's targets should be? Only the phase in force today, and only if what it asks for changed.
    /// (Adding or editing a future or finished phase must not rewrite a target you typed today.)
    public static func editNeedsReplan(old: DietPhase?, new: DietPhase, phases: [DietPhase], today: Date, calendar: Calendar = .current) -> Bool {
        guard active(phases, on: today, calendar: calendar)?.id == new.id else { return false }
        guard let old else { return true }
        return old.kind != new.kind || old.rateKgPerWeek != new.rateKgPerWeek || old.goalKg != new.goalKg || old.start != new.start || old.weeks != new.weeks
    }

    public static func sorted(_ phases: [DietPhase]) -> [DietPhase] { phases.sorted { $0.start < $1.start } }

    /// The phase in force on `day`. Between phases (a gap) there is none and the plain goal applies.
    public static func active(_ phases: [DietPhase], on day: Date, calendar: Calendar = .current) -> DietPhase? {
        let d = calendar.startOfDay(for: day)
        return sorted(phases).first { calendar.startOfDay(for: $0.start) <= d && d <= $0.end(calendar: calendar) }
    }

    /// Problems worth telling the user about (overlaps, bad lengths, a rate that disagrees with the phase type).
    public static func issues(_ phases: [DietPhase], calendar: Calendar = .current) -> [String] {
        var out: [String] = []
        let s = sorted(phases)
        for p in s where p.weeks < 1 { out.append("\(p.kind.title) needs at least 1 week.") }
        for (a, b) in zip(s, s.dropFirst()) where calendar.startOfDay(for: b.start) <= a.end(calendar: calendar) {
            out.append("\(a.kind.title) overlaps \(b.kind.title).")
        }
        for p in s {
            switch p.kind {
            case .cut where p.rateKgPerWeek > 0: out.append("A cut needs a negative rate.")
            case .leanBulk where p.rateKgPerWeek < 0: out.append("A bulk needs a positive rate.")
            default: break
            }
        }
        return out
    }

    /// Phase start days after `today` up to which targets will switch.
    public static func upcomingBoundaries(_ phases: [DietPhase], after today: Date, calendar: Calendar = .current) -> [Date] {
        sorted(phases).map { calendar.startOfDay(for: $0.start) }.filter { $0 > calendar.startOfDay(for: today) }
    }

    /// Projected weight from `today` (at `currentKg`) through the end of the last phase: each phase moves at its rate, then
    /// holds once its goal weight is reached. Phases already over, and gaps, hold weight flat.
    public static func projection(_ phases: [DietPhase], today: Date, currentKg: Double, calendar: Calendar = .current) -> [WeightPoint] {
        let s = sorted(phases)
        guard let latestEnd = s.map({ $0.end(calendar: calendar) }).max() else { return [] }          // overlapping phases: the longest one sets the range
        let t0 = calendar.startOfDay(for: today)
        let end = max(t0, latestEnd)
        var kg = currentKg
        var out = [WeightPoint(day: t0, kg: kg)]
        var d = t0
        while d < end {
            d = calendar.date(byAdding: .day, value: 1, to: d)!
            if let p = active(s, on: d, calendar: calendar) {
                var next = kg + p.rateKgPerWeek / 7
                if let g = p.goalKg {
                    // stop at the goal; if the weight is already past it (a goal on the wrong side), hold instead of jumping to it
                    if p.rateKgPerWeek < 0 { next = max(next, min(kg, g)) }
                    if p.rateKgPerWeek > 0 { next = min(next, max(kg, g)) }
                }
                kg = next
            }
            out.append(WeightPoint(day: d, kg: kg))
        }
        return out
    }

    /// Calories for a day under a phase: its rate through the same planner as any goal (cap, floor).
    public static func outcome(for phase: DietPhase, expenditure: Double, weightKg: Double, coachFloor: Double) -> TargetOutcome {
        // "The phase ends early (weight holds) once the weight reaches its goal": past the goal, the targets are maintenance, not a deficit.
        var kind = phase.kind.goalKind, rate = phase.rateKgPerWeek
        if let g = phase.goalKg, (kind == .lose && weightKg <= g) || (kind == .gain && weightKg >= g) { kind = .maintain; rate = 0 }
        return TargetPlanner.plan(expenditure: expenditure, kind: kind, requestedRateKgPerWeek: rate, weightKg: weightKg, coachFloor: coachFloor)
    }
}

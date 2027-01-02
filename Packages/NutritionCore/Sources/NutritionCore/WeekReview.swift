import Foundation

/// The check-in's look back at one week, and the one or two things most worth doing better.
public struct WeekReview: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
        public var kcal, protein, sodiumMg: Double
        public init(kcal: Double, protein: Double, sodiumMg: Double) { self.kcal = kcal; self.protein = protein; self.sodiumMg = sodiumMg }
    }

    public var countedDays: Int
    public var averageKcal: Double?
    public var targetKcal: Double
    public var proteinTarget: Double
    /// Counted days that reached at least 90% of the protein target.
    public var proteinDays: Int
    public var weighIns: Int
    public var averageSodiumMg: Double?
    /// At most two, most useful first: logging, then protein, weigh-ins, limits.
    public var improvements: [String]

    /// `days` are the week's fully counted days only; half-logged days are left out before this.
    public init(days: [Day], targetKcal: Double, proteinTarget: Double, weighIns: Int) {
        countedDays = days.count; self.targetKcal = targetKcal; self.proteinTarget = proteinTarget; self.weighIns = weighIns
        func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        averageKcal = mean(days.map(\.kcal))
        averageSodiumMg = mean(days.map(\.sodiumMg))
        proteinDays = proteinTarget > 0 ? days.filter { $0.protein >= proteinTarget * 0.9 }.count : 0
        var tips: [String] = []
        if days.count < 5 {
            tips.append("\(days.count) of 7 days counted. Log the whole day on 5 or more so the check-in has enough to go on.")
        }
        if proteinTarget > 0, !days.isEmpty, proteinDays * 2 < days.count, let average = mean(days.map(\.protein)) {
            let short = Int(((proteinTarget - average) / 5).rounded() * 5)
            tips.append("Protein reached your target on \(proteinDays) of \(days.count) days. About \(max(5, short)) g more a day would close the gap.")
        }
        if weighIns < 3 {
            tips.append("Weigh in at least 3 mornings a week, so one odd day doesn't swing the trend.")
        }
        if let s = averageSodiumMg, s > 2300 {
            tips.append("Sodium averaged \(Int((s / 100).rounded() * 100)) mg a day, over the 2,300 mg limit.")
        }
        improvements = Array(tips.prefix(2))
    }
}

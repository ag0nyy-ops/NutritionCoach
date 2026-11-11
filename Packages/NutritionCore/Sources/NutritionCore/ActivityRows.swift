import Foundation

/// Which Activity rings have something to show. HealthKit returns all three goals for an Apple Watch wearer; an iPhone-only user has no
/// exercise or stand goal (they come back nil or zero), so only Move is shown. Display only: nothing here reaches the coach or the expenditure.
public enum ActivityRows {
    public enum Metric: String, Sendable, Equatable { case move, exercise, stand }

    public static func visible(moveGoal: Double?, exerciseGoal: Double?, standGoal: Double?) -> [Metric] {
        var out: [Metric] = []
        if (moveGoal ?? 0) > 0 { out.append(.move) }
        if (exerciseGoal ?? 0) > 0 { out.append(.exercise) }
        if (standGoal ?? 0) > 0 { out.append(.stand) }
        return out
    }
}

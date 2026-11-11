import Foundation

public enum RingMacro: String, CaseIterable, Sendable, Hashable { case protein, carbs, fat }

/// Which macro ring sits where on the Summary card. Calories is always the outermost ring; the three macros follow outer to inner by their
/// share of the daily TARGET calories (protein g x 4, carbs g x 4, fat g x 9), largest outermost. Colours never change, only positions.
public enum MacroRingOrder {
    /// A tie (within half a calorie) is broken carbs, then protein, then fat.
    public static func order(protein: Double, carbs: Double, fat: Double) -> [RingMacro] {
        let kcal: [RingMacro: Double] = [.protein: max(0, protein) * 4, .carbs: max(0, carbs) * 4, .fat: max(0, fat) * 9]
        let tie: [RingMacro: Int] = [.carbs: 0, .protein: 1, .fat: 2]
        return RingMacro.allCases.sorted { a, b in
            let ka = (kcal[a]! * 2).rounded() / 2, kb = (kcal[b]! * 2).rounded() / 2       // half-calorie buckets
            return ka != kb ? ka > kb : tie[a]! < tie[b]!
        }
    }
}

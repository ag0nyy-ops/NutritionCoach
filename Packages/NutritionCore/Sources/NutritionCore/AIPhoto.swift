import Foundation

public enum AIConfidence: String, Sendable, Codable, CaseIterable { case high, medium, low }

/// One food the on-device model saw in a photo. Everything here is a *guess* until it's matched to a database entry:
/// the name and barcode are used to look the food up, the grams are an estimated portion, and the macros are only a last resort.
public struct AIPhotoItem: Sendable, Equatable {
    public var name: String
    public var brand: String
    public var barcode: String
    public var estimatedGrams: Double
    public var confidence: AIConfidence
    /// The model's whole-portion estimate, used only when no database match exists (shown as "AI estimate").
    public var estimatedNutrition: Nutrition?
    public init(name: String, brand: String = "", barcode: String = "", estimatedGrams: Double, confidence: AIConfidence = .medium, estimatedNutrition: Nutrition? = nil) {
        self.name = name; self.brand = brand; self.barcode = barcode; self.estimatedGrams = estimatedGrams
        self.confidence = confidence; self.estimatedNutrition = estimatedNutrition
    }
}

public enum AIPhoto {
    /// The size to draw a photo at so its long edge is `maxEdge` (never upscaled, never below 1 pt on the short edge).
    public static func scaledSize(width: Double, height: Double, maxEdge: Double = 1024) -> (width: Double, height: Double) {
        let long = max(width, height)
        guard long > maxEdge, long > 0 else { return (width, height) }
        let k = maxEdge / long
        return (max(1, (width * k).rounded()), max(1, (height * k).rounded()))
    }

    /// Drops blanks and exact duplicates, bounds absurd portions (a plate isn't 40 kg), and discards macro guesses that
    /// can't add up (a 10-kcal portion with 80 g of fat), so a hallucination can't reach the log looking plausible.
    public static func clean(_ items: [AIPhotoItem]) -> [AIPhotoItem] {
        var seen = Set<String>()
        return items.compactMap { i in
            let name = i.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased() + "|" + i.barcode).inserted else { return nil }
            var item = i
            item.name = name
            item.estimatedGrams = min(max(i.estimatedGrams, 1), 2500)
            item.barcode = i.barcode.filter(\.isNumber)
            if let n = i.estimatedNutrition {
                let fromMacros = n.protein * 4 + n.carbs * 4 + n.fat * 9
                let sane = n.kcal > 0 && n.kcal <= 4000 && (fromMacros == 0 || abs(fromMacros - n.kcal) <= max(60, n.kcal * 0.45))
                item.estimatedNutrition = sane ? n : nil
            }
            return item
        }
    }
}

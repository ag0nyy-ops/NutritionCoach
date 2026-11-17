import Foundation

/// What the numbers on the label are "per": a serving (US panels) or 100 g / 100 ml (most of the rest of the world).
public enum LabelBasis: String, Sendable, Equatable { case perServing, per100g }

public struct ParsedLabel: Sendable, Equatable {
    public var basis = LabelBasis.perServing
    public var servingText: String?          // "2/3 cup (55g)"
    public var servingGrams: Double?
    public var servingsPerContainer: Double?
    public var kcal: Double?
    public var protein: Double?, carbs: Double?, fat: Double?
    public var fiber: Double?, sugar: Double?, sodiumMg: Double?
    public init() {}

    /// Enough to build a food: calories and at least one macro.
    public var isUsable: Bool { kcal != nil && (protein != nil || carbs != nil || fat != nil) }
    /// Per-serving values; the caller scales to per-100 g once it knows the serving weight.
    public var perServing: Nutrition {
        Nutrition(kcal: kcal ?? 0, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0,
                  fiber: fiber ?? 0, sugar: sugar ?? 0, sodiumMg: sodiumMg ?? 0)
    }
}

/// Turns OCR text from a "Nutrition Facts" panel into numbers. Pure: Vision does the reading elsewhere.
public enum LabelParser {
    public static func parse(lines rawLines: [String]) -> ParsedLabel {
        // "1,200 mg" is a thousands comma (dropped); "10,8 g" is a decimal comma
        let lines = rawLines.map { $0.lowercased().replacingOccurrences(of: #"(?<=\d),(?=\d{3}(?!\d))"#, with: "", options: .regularExpression).replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces) }
        var out = ParsedLabel()

        // first number after `key` on its line, else the first number on the next line. `unit` lets us skip "%DV" columns.
        func value(_ key: String, excluding: [String] = []) -> Double? {
            for (i, l) in lines.enumerated() {
                guard let r = l.range(of: key, options: .regularExpression), !excluding.contains(where: { l.contains($0) }) else { continue }
                if let v = firstNumber(in: String(l[r.upperBound...])) { return v }
                if i + 1 < lines.count, let v = firstNumber(in: lines[i + 1]), !lines[i + 1].contains("%") || v > 0 { return v }
            }
            return nil
        }
        out.kcal = value(#"calories(?!\s*from)"#, excluding: ["from fat"])
        // "Energy 1046 kJ / 250 kcal": the number before "kcal", never the kJ
        if let l = lines.first(where: { $0.contains("kcal") && ($0.contains("energy") || $0.contains("energie") || $0.contains("calor")) }) ?? lines.first(where: { $0.contains("kcal") }),
           let r = l.range(of: #"(\d+(?:\.\d+)?)\s*kcal"#, options: .regularExpression) { out.kcal = firstNumber(in: String(l[r])) }
        out.fat = value(#"total\s*fat|^fat"#)
        out.carbs = value(#"total\s*carb\w*|carbohydrate"#)
        out.fiber = value(#"dietary\s*fib\w*|^fiber"#)
        out.sugar = value(#"total\s*sugars?|^sugars?"#, excluding: ["added"])
        out.protein = value(#"protein"#)
        // per 100 g / 100 ml (first column on a two-column label) or per serving
        let text = lines.joined(separator: "\n")
        let per100 = text.range(of: #"(per|pro|par)\s*100\s*(g|ml)\b"#, options: .regularExpression) != nil
        out.basis = per100 ? .per100g : .perServing
        out.sodiumMg = value(#"sodium"#)

        if let l = lines.first(where: { $0.contains("serving size") }) {
            let tail = String(l[l.range(of: "serving size")!.upperBound...]).trimmingCharacters(in: .whitespaces)
            out.servingText = tail.isEmpty ? nil : tail
            if let r = tail.range(of: #"\(?\s*(\d+(?:\.\d+)?)\s*g\b"#, options: .regularExpression) {
                out.servingGrams = firstNumber(in: String(tail[r]))
            } else if let r = tail.range(of: #"(\d+(?:\.\d+)?)\s*(?:ml)\b"#, options: .regularExpression) {
                out.servingGrams = firstNumber(in: String(tail[r]))      // ml ≈ g for most drinks
            }
        }
        if let l = lines.first(where: { $0.contains("servings per") || $0.contains("serving per") }) {
            let tail = l.range(of: #"per\s*(container|package)"#, options: .regularExpression).map { String(l[$0.upperBound...]) } ?? l
            out.servingsPerContainer = firstNumber(in: tail) ?? firstNumber(in: l)
        }
        return out
    }

    private static func firstNumber(in s: String) -> Double? {
        guard let r = s.range(of: #"\d+(?:\.\d+)?"#, options: .regularExpression) else { return nil }
        // ignore a number that's a percent daily value
        var after = s[r.upperBound...]; after = after.drop { $0 == " " }
        if after.hasPrefix("%") { return nil }
        return Double(s[r])
    }
}

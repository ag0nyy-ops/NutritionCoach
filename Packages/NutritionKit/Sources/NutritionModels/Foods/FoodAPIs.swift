import Foundation
import NutritionCore

/// Parsers for Open Food Facts and USDA FoodData Central responses. Pure (Data in, candidates out) so they're
/// tested against real captured responses.
public enum FoodAPI {
    private static func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let s = v as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    // MARK: Open Food Facts

    public static func parseOFFSearch(_ data: Data) -> [FoodCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let products = (root["products"] ?? root["hits"]) as? [[String: Any]] else { return [] }      // "hits": search.openfoodfacts.org
        return products.compactMap(offCandidate)
    }

    public static func parseOFFProduct(_ data: Data) -> FoodCandidate? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["status"] as? Int) == 1, let p = root["product"] as? [String: Any] else { return nil }
        return offCandidate(p)
    }

    private static func offCandidate(_ p: [String: Any]) -> FoodCandidate? {
        let name = (p["product_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty, let n = p["nutriments"] as? [String: Any] else { return nil }
        let kcal = num(n["energy-kcal_100g"]) ?? num(n["energy_100g"]).map { $0 / 4.184 }
        let protein = num(n["proteins_100g"]), carbs = num(n["carbohydrates_100g"]), fat = num(n["fat_100g"])
        guard let kcal = kcal ?? derivedKcal(protein, carbs, fat) else { return nil }
        let per100 = Nutrition(kcal: max(0, kcal), protein: max(0, protein ?? 0), carbs: max(0, carbs ?? 0), fat: max(0, fat ?? 0),
                               fiber: max(0, num(n["fiber_100g"]) ?? 0), sugar: max(0, num(n["sugars_100g"]) ?? 0),
                               sodiumMg: max(0, (num(n["sodium_100g"]) ?? 0) * 1000),
                               satFat: max(0, num(n["saturated-fat_100g"]) ?? 0), cholesterolMg: max(0, (num(n["cholesterol_100g"]) ?? 0) * 1000))
        var micros: NutrientAmounts = [:]
        for nutrient in Nutrient.allCases {
            if let key = nutrient.offKey, let v = num(n["\(key)_100g"]), v >= 0 { micros[nutrient.rawValue] = nutrient.unit.convert(v, from: .g) }   // OFF reports grams
        }
        let serving = ServingResolver.resolve(.openFoodFacts(servingSize: p["serving_size"] as? String, servingQuantity: num(p["serving_quantity"])))
        let brand = ((p["brands"] as? [String])?.first ?? (p["brands"] as? String)?.split(separator: ",").first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        let code = p["code"] as? String
        var c = FoodCandidate(name: name, brand: brand, barcode: code, externalID: code, source: .off, state: Cooking.guessState(from: name),
                              per100g: per100, servingGrams: serving.serving.grams, servingLabel: serving.serving.label, micros: micros)
        let text = ((p["ingredients_text_en"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? p["ingredients_text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let additives = (p["additives_tags"] as? [String] ?? []).compactMap { $0.split(separator: ":").last.map { $0.lowercased() } }
        let nova = num(p["nova_group"]).map(Int.init).flatMap { (1...4).contains($0) ? $0 : nil }
        let label = LabelDetail(ingredients: (text ?? "").isEmpty ? nil : text, additives: additives, nova: nova)
        if !label.isEmpty { c.label = label }
        return c
    }

    private static func derivedKcal(_ p: Double?, _ c: Double?, _ f: Double?) -> Double? {
        guard p != nil || c != nil || f != nil else { return nil }
        return (p ?? 0) * 4 + (c ?? 0) * 4 + (f ?? 0) * 9
    }

    // MARK: USDA FoodData Central

    public static func parseUSDASearch(_ data: Data) -> [FoodCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let foods = root["foods"] as? [[String: Any]] else { return [] }
        return foods.compactMap(usdaCandidate)
    }

    private static func usdaCandidate(_ f: [String: Any]) -> FoodCandidate? {
        guard let desc = f["description"] as? String, let nutrients = f["foodNutrients"] as? [[String: Any]] else { return nil }
        var byID: [Int: Double] = [:]
        var micros: NutrientAmounts = [:]
        for n in nutrients {
            guard let id = n["nutrientId"] as? Int, let v = num(n["value"]) else { continue }
            byID[id] = v
            if let nutrient = Nutrient.byUSDAID[id], v >= 0 {
                let from: NutrientUnit = ["MG": .mg, "UG": .mcg][(n["unitName"] as? String)?.uppercased() ?? ""] ?? .g
                micros[nutrient.rawValue] = nutrient.unit.convert(v, from: from)
            }
        }
        if micros[Nutrient.sugar.rawValue] == nil, let v = byID[1063] { micros[Nutrient.sugar.rawValue] = max(0, v) }
        let protein = byID[1003], fat = byID[1004], carbs = byID[1005].map { max(0, $0) }   // "by difference" can dip negative
        // Foundation foods report energy under the Atwater ids, not 1008.
        guard let kcal = byID[1008] ?? byID[2047] ?? byID[2048] ?? derivedKcal(protein, carbs, fat) else { return nil }
        let per100 = Nutrition(kcal: max(0, kcal), protein: max(0, protein ?? 0), carbs: carbs ?? 0, fat: max(0, fat ?? 0),
                               fiber: max(0, byID[1079] ?? 0), sugar: max(0, byID[2000] ?? byID[1063] ?? 0), sodiumMg: max(0, byID[1093] ?? 0),
                               satFat: max(0, byID[1258] ?? 0), cholesterolMg: max(0, byID[1253] ?? 0))
        let brand = (f["brandName"] as? String) ?? (f["brandOwner"] as? String) ?? ""
        // Branded foods carry a label serving; FNDDS search results carry `foodMeasures`; SR Legacy and Foundation results carry neither
        // (their portions come from the bundled USDA index, joined by fdcId).
        let measures = ((f["foodMeasures"] as? [[String: Any]]) ?? []).compactMap { m -> FoodPortionInfo? in
            guard let g = num(m["gramWeight"]), g > 0 else { return nil }
            return FoodPortionInfo(text: m["disseminationText"] as? String, gramWeight: g, rank: (m["rank"] as? Int) ?? 0)
        }
        let resolved = ServingResolver.resolve(ServingFacts(labelSize: num(f["servingSize"]), labelUnit: f["servingSizeUnit"] as? String,
                                                            household: f["householdServingFullText"] as? String, portions: measures, kcalPer100g: kcal))
        let id = (f["fdcId"] as? Int).map(String.init)
        var c = FoodCandidate(name: prettify(desc), brand: brand, barcode: (f["gtinUpc"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                             externalID: id, source: .usda, state: Cooking.guessState(from: desc), per100g: per100,
                             servingGrams: resolved.serving.grams, servingLabel: resolved.serving.label, micros: micros)
        c.servings = resolved.alternates
        if let text = (f["ingredients"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { c.label = LabelDetail(ingredients: text) }
        return c
    }

    /// "CHICKEN, BREAST, RAW" -> "Chicken, Breast, Raw"; leaves mixed-case names alone.
    static func prettify(_ s: String) -> String { s == s.uppercased() ? s.capitalized : s }
}

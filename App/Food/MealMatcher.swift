import SwiftUI
import NutritionCore
import NutritionModels

/// Resolves things a person (or the on-device model) said they ate into foods and grams:
/// your library first, then the on-device food database, then the network. Numbers always come from a database entry: the model only
/// says what was eaten and how much, and an item with no entry stays empty until it is picked by hand.
@MainActor struct MealMatcher {
    let local: [FoodCandidate]
    let usdaKey: String

    init(library: [FoodItem]) {
        local = library.map(FoodRepository.candidate)
        usdaKey = SharedStore.usdaKey
    }

    // MARK: from a sentence

    func row(for item: ParsedFoodItem) async -> DescribedRow {
        // this iPhone first (your foods and the on-device index); the network only when nothing you have eaten before matches
        let query = item.brand.isEmpty ? item.query : item.brand + " " + item.query
        var pool = await FoodSearchHub.shared.foods(for: query, library: local, online: false)
        if pool.first.map({ $0.useCount > 0 || $0.isFavorite }) != true, pool.count < 3 {
            pool = await FoodSearchHub.shared.foods(for: query, library: local)
        }
        pool = prefer(DescribeMatching.rerank(pool, for: item), for: item)
        guard let best = pool.first else {
            return DescribedRow(item: item, match: nil, alternates: [], grams: 0, estimated: false, confidence: "Tap to search")
        }
        return makeRow(item, best, Array(pool.prefix(8)))
    }

    // MARK: from a photo

    func row(for ai: AIPhotoItem) async -> DescribedRow {
        let parsed = ParsedFoodItem(query: ai.name, quantity: ai.estimatedGrams, unit: .gram)
        // 1. a barcode the model read is the most reliable key there is
        if !ai.barcode.isEmpty {
            let lib = local.first { ($0.barcode ?? "").drop(while: { $0 == "0" }) == ai.barcode.drop(while: { $0 == "0" }) }
            let hit: FoodCandidate?
            if let lib { hit = lib } else { hit = await FoodSearchHub.shared.lookup(barcode: ai.barcode, usdaKey: usdaKey) }
            if let hit {
                var r = makeRow(parsed, hit, [hit])
                r.grams = ai.estimatedGrams > 1 ? ai.estimatedGrams : hit.servingGrams; r.estimated = ai.estimatedGrams <= 1 ? false : true
                r.confidence = "\(hit.source.label) · barcode match"; r.dot = .green
                return r
            }
        }
        // 2. by name (and brand), like a typed description
        var r = await row(for: ParsedFoodItem(query: [ai.brand, ai.name].filter { !$0.isEmpty }.joined(separator: " "), quantity: ai.estimatedGrams, unit: .gram))
        r.item = parsed
        if r.match != nil {
            r.estimated = true                                                   // the weight is the model's estimate; the nutrition is the database's
            r.dot = ai.confidence == .high ? .green : (ai.confidence == .medium ? .yellow : .orange)
            r.confidence = "\(r.confidence) · weight estimated from photo"
            return r
        }
        // 3. nothing in any database: no numbers at all (the model's own guesses are never logged); the row asks for a pick
        r.dot = .orange; r.grams = ai.estimatedGrams; r.estimated = true
        r.confidence = "No database match · tap to search"
        return r
    }

    // MARK: shared

    /// Meats are weighed raw unless the sentence says otherwise; "cooked rice" means the cooked entry.
    private func prefer(_ pool: [FoodCandidate], for item: ParsedFoodItem) -> [FoodCandidate] {
        let words = Set(FoodText.words(item.query))
        let wantsCooked = !words.isDisjoint(with: ["cooked", "grilled", "roasted", "boiled", "baked"])
        let wantsRaw = words.contains("raw") || (!wantsCooked && Cooking.defaultsToRaw(item.query))
        let top = Array(pool.prefix(6))
        guard wantsRaw || wantsCooked else { return pool }
        let want: FoodState = wantsCooked ? .cooked : .raw
        if let i = top.firstIndex(where: { $0.state == want && $0.useCount == 0 && !$0.isFavorite }) ?? top.firstIndex(where: { $0.state == want }), i > 0 {
            var p = pool; let c = p.remove(at: i); p.insert(c, at: 0); return p
        }
        return pool
    }

    func makeRow(_ item: ParsedFoodItem, _ food: FoodCandidate, _ alts: [FoodCandidate]) -> DescribedRow {
        let (g, est) = DescribeResolver.grams(for: item, matched: food)
        let words = Set(FoodText.words(item.query))
        let wantsCooked = !words.isDisjoint(with: ["cooked", "grilled", "roasted", "boiled", "baked"])
        let prep: FoodState = food.canSwitchPrep ? (wantsCooked ? .cooked : food.state) : .none
        let score = FoodSearch.textScore(food, query: item.query)
        let conf: String
        if food.isFavorite { conf = "Your favorites" } else if food.useCount > 0 { conf = "Your foods" }
        else { conf = "\(food.source.label) · \(score >= 30 ? "high" : "check") match" }
        var row = DescribedRow(item: item, match: food, alternates: alts, grams: g, estimated: est, prep: prep, confidence: conf)
        row.dot = (food.isFavorite || food.useCount > 0 || score >= 30) ? .green : .yellow
        // one "serving" that comes out like a platter gets a second look, never a silent change
        if DescribeMatching.needsCheck(kcal: row.nutrition.kcal, item: item) { row.dot = .yellow; row.confidence = "\(conf) · check the portion" }
        return row
    }
}

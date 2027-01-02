import Foundation

/// What the score is worked out from. Numbers are per 100 g.
public struct ScoreInput: Sendable {
    public var name: String
    public var category: String
    public var per100g: Nutrition
    public var micros: NutrientAmounts
    /// The label's ingredient list. A generic food (an apple, cooked chicken) has none: its name is its ingredient.
    public var ingredients: String?
    public var generic: Bool
    /// Open Food Facts additive codes ("e330") and NOVA group (1 unprocessed ... 4 ultra-processed), when known.
    public var additives: [String]
    public var nova: Int?

    public init(name: String, category: String = "", per100g: Nutrition, micros: NutrientAmounts = [:], ingredients: String? = nil,
                generic: Bool = false, additives: [String] = [], nova: Int? = nil) {
        self.name = name; self.category = category; self.per100g = per100g; self.micros = micros
        self.ingredients = ingredients; self.generic = generic; self.additives = additives; self.nova = nova
    }
}

/// What the person avoids. `tags` use the list's `mattersFor` names (allergy_peanut, pku, celiac ...); `words` are free text.
public struct ScoreProfile: Sendable, Equatable {
    public var tags: Set<String>
    public var words: [String]
    public init(tags: Set<String> = [], words: [String] = []) { self.tags = tags; self.words = words }
}

public enum ScoreLabel: String, Sendable, CaseIterable {
    case amazing = "Amazing", great = "Great", good = "Good", okay = "Okay", couldBeBetter = "Could be better"
    case wouldntRecommend = "Wouldn't recommend", avoid = "Avoid"
    public init(_ value: Int) {
        self = switch value {
        case 90...: .amazing
        case 80...: .great
        case 60...: .good
        case 40...: .okay
        case 20...: .couldBeBetter
        case 10...: .wouldntRecommend
        default: .avoid
        }
    }
}

public enum ScoreConfidence: String, Sendable { case high, medium, low }

public struct ScoreReason: Sendable, Equatable {
    public let text: String
    /// Points on the 0-100 score; 0 for a note that explains a limit.
    public let points: Int
}

public struct FoodScore: Sendable, Equatable {
    /// nil = not enough information to give a number.
    public var value: Int?
    /// nil for cooking basics (and when there is no number).
    public var label: ScoreLabel?
    public var basicNote: String?
    public var avoidReason: String?
    public var reasons: [ScoreReason] = []
    public var confidence: ScoreConfidence = .low
    public var unrecognised: [String] = []
}

/// Rates a food: 60% what is in it and how processed it is, 40% its nutrients, then the limits.
/// A long list never lowers the score by itself: harmless additives, water, herbs and vitamins are not counted at all.
public enum FoodScorer {
    private static let harmlessBulk: Set<String> = ["pectin", "gelatin", "xanthan-gum", "guar-gum", "soy-lecithin", "lecithin"]
    private static let starches: Set<String> = ["modified-starch", "corn-starch", "tapioca-starch", "potato-starch", "rice-starch"]
    private static let curing: Set<String> = ["sodium-nitrite", "sodium-nitrate", "celery-powder"]

    private struct Slot { var quality: Double; var whole: Bool; var weight: Double }
    private struct Read {
        var slots: [Slot] = []
        var ids: [String] = []                       // every additive-list entry found, in order
        var minorIDs: Set<String> = []
        var majorIDs: Set<String> = []
        var classes: Set<PlainFoodClass> = []
        var unknown: [String] = []
        var made = false                             // ground, pressed or cultured: good food, but not "barely processed"
        var sugarRank: Int? = nil, sugarOnlyMinor = false, juice = false, plainWater = false
        var foodCount = 0
    }

    public static func score(_ input: ScoreInput, profile: ScoreProfile = .init(), base: IngredientBase = .bundled) -> FoodScore {
        let listText = input.ingredients?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.generic || !(listText ?? "").isEmpty else {
            return FoodScore(value: nil, reasons: [.init(text: "No ingredient list, so there's not enough to go on.", points: 0)])
        }
        let label = IngredientLabel(input.generic ? "" : listText ?? "")
        var read = input.generic ? readGeneric(input, base) : readList(label, base)
        // yogurt, cheese, nut butter, flour and pasta can be great, not amazing
        if ["yogurt", "kefir", "cheese", "pasta"].contains(where: { input.name.lowercased().contains($0) })
            || base.matches(input.name).plain.contains(.milled) { read.made = true }
        for code in input.additives {                // database additive codes the text didn't name
            for id in base.matches(code).ids where !read.ids.contains(id) { read.ids.append(id); read.majorIDs.insert(id) }
        }
        let found = read.ids.compactMap { base[$0] }
        let name = input.name.lowercased(), category = input.category.lowercased()
        let n = input.per100g
        let energy = max(n.kcal, 40)
        func per100kcal(_ v: Double) -> Double { v / energy * 100 }

        var out = FoodScore()
        out.unrecognised = read.unknown
        var reasons: [ScoreReason] = []

        // MARK: ingredients (60%)
        let totalWeight = read.slots.reduce(0) { $0 + $1.weight }
        let water = read.slots.isEmpty && n.kcal < 5 && read.plainWater && found.allSatisfy { $0.category == "flavor" || $0.category == "acid_leavening" }
        let foodQuality = water ? 100 : totalWeight > 0 ? read.slots.reduce(0) { $0 + $1.quality * $1.weight } / totalWeight : 60
        let wholeShare = water ? 1 : totalWeight > 0 ? read.slots.reduce(0) { $0 + ($1.whole ? $1.weight : 0) } / totalWeight : 0

        // additives: strongest first, each extra one counts half
        let additiveCategories: Set<String> = ["sugar_added", "fat_oil", "allergen", "sodium_source"]
        let concerns = found.filter { !additiveCategories.contains($0.category) && $0.concern > .none }
            .sorted { $0.concern > $1.concern }
        var penalty = 0.0
        for (i, e) in concerns.enumerated() {
            let full: Double = e.concern == .strong ? 15 : e.concern == .mixed ? 8 : 3
            penalty += i == 0 ? full : full / 2
        }
        penalty = min(25, penalty)
        let ultra = !water && (input.nova == 4 || found.contains {
            ["color_synthetic", "sweetener_high_intensity", "flavor", "emulsifier_thickener"].contains($0.category)
                && !harmlessBulk.contains($0.id) && !starches.contains($0.id) && !["vanilla-extract", "spices"].contains($0.id)
        })
        let ingredientScore = max(0, foodQuality - penalty - (ultra ? 10 : 0))

        // MARK: nutrients (40%)
        let meatOrDairy = read.classes.contains(.meat) || read.classes.contains(.dairy)
        let processed = !(wholeShare > 0.8 && found.allSatisfy { $0.concern == .none })
        let juice = read.juice
        var added = input.micros["addedSugar"] ?? estimatedAddedSugar(input, read)
        if juice { added = n.sugar }                                       // juice sugar counts as free sugar
        let sugarShare = n.kcal > 5 ? min(1, added * 4 / n.kcal) : 0
        let fiber = per100kcal(n.fiber), protein = per100kcal(n.protein), sat = per100kcal(n.satFat)
        var nutrition = 50 + min(30, fiber * 12) + min(30, protein * 3.5) - min(60, sugarShare * 120)
        let satCounts = meatOrDairy || (processed && wholeShare < 0.8)     // nuts, fish, eggs and avocado keep their own fat
        let satPenalty = satCounts ? min(35, max(0, sat - 1) * 12) : 0
        nutrition = water ? 100 : min(100, max(0, nutrition - satPenalty))

        // salt: a sliding cost by amount. A plain whole food's own sodium doesn't count.
        let saltListed = found.contains { $0.category == "sodium_source" }
            || (input.generic && ["salted", "with salt", "canned", "cured", "pickled"].contains { name.contains($0) } && !name.contains("unsalted"))
        let saltCounts = saltListed || (processed && wholeShare < 0.8)
        // the smaller of "per 100 g" and "per 100 kcal", so watery foods aren't punished for having few calories
        let salty = min(n.sodiumMg, per100kcal(n.sodiumMg))
        let saltPenalty = saltCounts ? min(25, max(0, salty - 100) * 0.12) : 0

        var raw = 0.6 * ingredientScore + 0.4 * nutrition - saltPenalty
        // a treat made of real food and sugar, and nothing else (ice cream of cream, milk, sugar, eggs, vanilla)
        let realTreat = read.sugarRank != nil && wholeShare >= 0.75 && read.slots.allSatisfy { $0.whole || $0.quality == 10 }
            && concerns.isEmpty && !ultra && sugarShare <= 0.3
        if realTreat { raw += 8 }

        // reasons, biggest first
        if water { reasons.append(.init(text: "Just water", points: 0)) }
        else if foodQuality >= 85 { reasons.append(.init(text: "Mostly whole food", points: Int((foodQuality - 60) * 0.6))) }
        else if totalWeight > 0, foodQuality < 55 { reasons.append(.init(text: "Mostly refined ingredients, sugar or oil", points: -Int((60 - foodQuality) * 0.6))) }
        for e in concerns.prefix(3) { reasons.append(.init(text: e.name, points: -Int((e.concern == .strong ? 15.0 : e.concern == .mixed ? 8 : 3) * 0.6))) }
        if realTreat { reasons.append(.init(text: "Made from real food", points: 8)) }
        if ultra { reasons.append(.init(text: "Ultra-processed", points: -6)) }
        if fiber >= 1.5 { reasons.append(.init(text: "Good fiber", points: Int(min(30, fiber * 12) * 0.4))) }
        if protein >= 5 { reasons.append(.init(text: "Good protein", points: Int(min(30, protein * 3.5) * 0.4))) }
        if sugarShare >= 0.08 { reasons.append(.init(text: juice ? "Sugar, even from juice" : "Added sugar", points: -Int(min(60, sugarShare * 120) * 0.4))) }
        if satPenalty >= 8 { reasons.append(.init(text: "Saturated fat", points: -Int(satPenalty * 0.4))) }
        if saltPenalty >= 3 { reasons.append(.init(text: "Salt", points: -Int(saltPenalty))) }

        // MARK: limits. A capped food is squeezed into the band under the cap, so capped foods still rank against each other.
        func limit(_ lo: Double, _ hi: Double, _ why: String) {
            let squeezed = min(raw, lo + max(0, raw) * (hi - lo) / 100)
            if squeezed < raw { raw = squeezed; reasons.append(.init(text: why, points: 0)) }
        }
        let curedMeat = read.classes.contains(.meat) && found.contains { curing.contains($0.id) }
            || (input.generic && ["bacon", "hot dog", "salami", "pepperoni", "bologna", "frankfurter", "cured"].contains { name.contains($0) })
        if curedMeat { limit(20, 39, "Nitrite-cured meat can only score so high") }
        if !meatOrDairy && (input.micros["transFat"] ?? 0) >= 0.5 { limit(20, 39, "Has trans fat") }
        if !juice && sugarShare >= 0.5 && fiber < 1.5 && protein < 3 { limit(10, 19, "Half or more of it is added sugar") }
        if juice { if raw > 39 { raw = 39; reasons.append(.init(text: "Juice is capped: it's the sugar without the fruit", points: 0)) } }
        let snackText = name + " " + category
        let fried = ["chips", "crisps", "puffs", "fries", "fried", "doughnut", "donut"].contains { snackText.contains($0) }
            && !["baked", "chocolate chips", "oven", "air-popped"].contains { snackText.contains($0) } && n.fat >= 10
        if fried { limit(10, 29, "Deep-fried snack") }
        for e in found where !["sugar_added", "sodium_source"].contains(e.category) {
            if e.concern == .strong && !curing.contains(e.id) { limit(20, 39, "\(e.name): strong evidence of harm") }
            // mixed evidence: a smaller cap when it's only in the "2% or less" tail (my reading of "by likely amount")
            if e.concern == .mixed { read.majorIDs.contains(e.id) ? limit(40, 59, "\(e.name): the evidence is mixed") : limit(50, 69, "\(e.name): the evidence is mixed") }
        }
        // amazing is whole or minimally processed only
        let minimal = !read.made && (input.nova == 1 || wholeShare >= 0.99 && added < 1 && !saltListed && found.allSatisfy { $0.concern == .none } && !ultra)
            || water && found.isEmpty
        if !minimal { limit(70, 89, "Amazing is for whole and barely processed foods") }
        // great is also open to packaged food: mostly whole, little added sugar, reasonable salt
        if !minimal && (wholeShare < 0.6 || sugarShare > 0.08 || (saltCounts && salty > 300)) { limit(60, 79, "Great needs mostly whole ingredients, little sugar and reasonable salt") }

        var value = Int(min(100, max(10, raw)).rounded())    // 0-9 is only for the reasons below: "you shouldn't have it at all"

        // MARK: avoid
        out.avoidReason = avoidReason(found: found, label: label, input: input, profile: profile, base: base)
        if let why = out.avoidReason { value = min(value, 5); reasons.insert(.init(text: why, points: 0), at: 0) }

        out.value = value
        let basic = basicNote(input.name, foodCount: read.foodCount)
        out.basicNote = basic
        out.label = basic != nil && out.avoidReason == nil ? nil : ScoreLabel(value)
        if basic != nil && n.kcal < 5 && out.avoidReason == nil { out.value = nil }   // salt: a number would mean nothing
        out.reasons = reasons.sorted { abs($0.points) > abs($1.points) }
        let unknown = read.unknown.count
        out.confidence = unknown > 2 ? .low : (unknown > 0 || input.generic) ? .medium : .high
        return out
    }

    // MARK: - reading the list

    private static func readList(_ label: IngredientLabel, _ base: IngredientBase) -> Read {
        var read = Read()
        var rank = 0

        /// The food quality of one piece, or nil when it isn't food (an additive, water, salt, a vitamin).
        func quality(_ item: IngredientLabel.Item) -> (Double, Bool)? {
            let m = base.matches(item.text)
            for id in m.ids {
                if !read.ids.contains(id) { read.ids.append(id) }
                if item.minor { read.minorIDs.insert(id) } else { read.majorIDs.insert(id) }
            }
            read.classes.formUnion(m.plain)
            let entries = m.ids.compactMap { base[$0] }
            let sugar = entries.first { $0.category == "sugar_added" }
            if sugar != nil && !(m.plain.contains(.juice) && sugar?.id != "fruit-juice-concentrate") { return (10, false) }
            if m.plain.contains(.juice) { read.juice = true; return (80, false) }
            if m.plain.contains(.refined) { return (45, false) }
            if m.plain.contains(.milled) { read.made = true; return (100, true) }
            if m.plain.contains(.whole) || m.plain.contains(.meat) || m.plain.contains(.dairy) {
                if entries.contains(where: { $0.category == "fat_oil" }) { return oil(entries) }     // "peanut oil" is an oil
                return (100, true)
            }
            if entries.contains(where: { $0.category == "fat_oil" }) { return oil(entries) }
            if entries.contains(where: { starches.contains($0.id) || $0.id == "maltodextrin" }) { return (45, false) }
            if entries.contains(where: { $0.category == "allergen" }) {
                return entries.contains { ["gluten", "semolina", "malt", "whey", "casein", "albumin"].contains($0.id) } ? (45, false) : (100, true)
            }
            if m.ids.isEmpty && m.plain.isEmpty {
                let words = IngredientBase.words(item.text)
                if words.isEmpty || words.allSatisfy({ ["and", "or", "and/or", "organic", "natural", "of", "the", "vitamins", "minerals", "vitamin", "mineral"].contains($0) }) { return nil }
                return item.parts.isEmpty ? (50, false) : nil
            }
            return nil
        }

        func oil(_ entries: [IngredientInfo]) -> (Double, Bool) {
            if entries.contains(where: { $0.id == "pho" }) { return (0, false) }
            if entries.contains(where: { ["olive-oil", "avocado-oil"].contains($0.id) }) { return (75, false) }
            return (50, false)
        }

        /// Adds the item's share of the list. A compound ("cheese sauce (milk, salt)") takes one place and splits it among its parts.
        func add(_ item: IngredientLabel.Item, weight: Double?) {
            let own = quality(item)
            var inside: [(q: Double, whole: Bool)] = []
            func walk(_ part: IngredientLabel.Item) {
                if let q = quality(part) { inside.append((q.0, q.1)) }
                part.parts.forEach(walk)
            }
            item.parts.forEach(walk)
            let isCompound = own == nil && !inside.isEmpty || base.matches(item.text).plain.isEmpty && base.matches(item.text).ids.isEmpty && !inside.isEmpty
            guard own != nil || isCompound else { return }
            let w: Double
            if let weight { w = weight } else if item.minor { w = 0.05 } else { rank += 1; w = 1 / Double(rank) }
            read.foodCount += 1
            if let own, own.0 == 10, read.sugarRank == nil { read.sugarRank = item.minor ? 99 : rank; read.sugarOnlyMinor = item.minor }
            if isCompound {
                let shares = inside.indices.map { 1 / Double($0 + 1) }, total = shares.reduce(0, +)
                for (i, p) in inside.enumerated() {
                    read.slots.append(Slot(quality: p.q, whole: p.whole, weight: w * shares[i] / total))
                    if p.q == 10, read.sugarRank == nil { read.sugarRank = item.minor ? 99 : rank + i; read.sugarOnlyMinor = item.minor }
                }
            } else if let own {
                read.slots.append(Slot(quality: own.0, whole: own.1, weight: w))
            }
        }
        label.items.forEach { add($0, weight: nil) }

        // unknown words, for the screen and the confidence
        func unknowns(_ items: [IngredientLabel.Item]) {
            for item in items {
                let m = base.matches(item.text)
                let words = IngredientBase.words(item.text)
                if item.parts.isEmpty, m.ids.isEmpty, m.plain.isEmpty, !words.isEmpty,
                   !words.allSatisfy({ ["and", "or", "and/or", "organic", "natural", "of", "the", "vitamins", "minerals", "vitamin", "mineral"].contains($0) }) {
                    read.unknown.append(item.text)
                }
                // "vegetable oil (sunflower, canola)": the parts only say which oil
                if !m.ids.contains(where: { base[$0]?.category == "fat_oil" }) { unknowns(item.parts) }
            }
        }
        unknowns(label.items)
        read.plainWater = label.allTexts.contains { $0.lowercased().hasSuffix("water") }
        return read
    }

    private static func readGeneric(_ input: ScoreInput, _ base: IngredientBase) -> Read {
        var read = Read()
        let name = input.name.lowercased()
        let m = base.matches(input.name)
        read.ids = m.ids.filter { base[$0].map { $0.category != "fortificant" } ?? false }
        read.majorIDs = Set(read.ids)
        read.classes = Set(m.plain)
        let category = input.category.lowercased()
        if category.contains("dairy") { read.classes.insert(.dairy) }
        if ["beef", "pork", "poultry", "lamb", "sausages"].contains(where: category.contains) { read.classes.insert(.meat) }
        let entries = m.ids.compactMap { base[$0] }
        let sweet = ["candy", "candies", "soda", "cola", "soft drink", "carbonated", "cookie", "cake", "doughnut", "donut", "ice cream", "sweetened"].contains { name.contains($0) } && !name.contains("unsweetened")
        let slot: Slot
        if m.plain.contains(.juice) { read.juice = true; slot = Slot(quality: 80, whole: false, weight: 1) }
        else if sweet { read.sugarRank = 1; slot = Slot(quality: 15, whole: false, weight: 1) }
        else if entries.contains(where: { $0.category == "sugar_added" }) { slot = Slot(quality: 10, whole: false, weight: 1); read.sugarRank = 1 }
        else if m.plain.contains(.refined) || ["white", "enriched", "refined"].contains(where: { name.contains($0) && !name.contains("egg white") && !name.contains("white bean") }) {
            slot = Slot(quality: 45, whole: false, weight: 1)
        } else if entries.contains(where: { $0.category == "fat_oil" }) {
            slot = Slot(quality: entries.contains { ["olive-oil", "avocado-oil"].contains($0.id) } ? 75 : 50, whole: false, weight: 1)
        } else if m.plain.contains(.milled) { read.made = true; slot = Slot(quality: 100, whole: true, weight: 1) }
        else if !m.plain.filter({ $0 != .ignored }).isEmpty || entries.contains(where: { $0.category == "allergen" }) { slot = Slot(quality: 100, whole: true, weight: 1) }
        else { read.unknown = [input.name]; slot = Slot(quality: 50, whole: false, weight: 1) }
        read.slots = [slot]
        read.foodCount = 1
        // "Oil, olive": the words are the other way round from the list
        if name.hasPrefix("oil,") {
            let good = name.contains("olive") || name.contains("avocado")
            read.slots = [Slot(quality: good ? 75 : 50, whole: false, weight: 1)]
            read.unknown = []
        }
        return read
    }

        private static func note(_ kind: String) -> String {
        switch kind {
        case "oil": "A cooking fat. Olive and avocado oil have the best evidence."
        case "butter": "Mostly saturated fat. Fine in small amounts."
        case "sugar": "Added sugar, even when it's natural. Use what the recipe needs."
        default: "Sodium. Taste before you add more."
        }
    }

    /// Oil, butter, honey, sugar and salt on their own are things you cook with, not foods to grade. Read by the name:
    /// "Oil, olive", "Butter, salted", "Table salt", but not "peanut butter" or a soda that is mostly sugar.
    private static func basicNote(_ name: String, foodCount: Int) -> String? {
        guard foodCount <= 1 else { return nil }
        let head = (name.lowercased().split(separator: ",").first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        if head == "oil" || head.hasSuffix(" oil") { return note("oil") }
        if ["butter", "salted butter", "unsalted butter"].contains(head) { return note("butter") }
        if ["sugar", "sugars", "white sugar", "brown sugar", "honey", "syrup", "syrups", "maple syrup"].contains(head) { return note("sugar") }
        if ["salt", "table salt", "sea salt", "kosher salt"].contains(head) { return note("salt") }
        return nil
    }

    /// Grams of added sugar per 100 g when the label doesn't say: from how early a sweetener is listed.
    private static func estimatedAddedSugar(_ input: ScoreInput, _ read: Read) -> Double {
        let total = input.per100g.sugar
        guard let rank = read.sugarRank, total > 0 else { return 0 }
        if read.sugarOnlyMinor || rank == 99 { return min(total, 2) }
        let dairySugar = read.classes.contains(.dairy) ? 4.8 : 0      // milk's own sugar isn't added
        let share = rank <= 1 ? 1.0 : rank == 2 ? 0.75 : rank == 3 ? 0.6 : 0.4
        return max(0, total - dairySugar) * share
    }

    private static func avoidReason(found: [IngredientInfo], label: IngredientLabel, input: ScoreInput, profile: ScoreProfile, base: IngredientBase) -> String? {
        if found.contains(where: { $0.id == "pho" }) { return "Avoid: partially hydrogenated oil (trans fat)" }
        // allergy words can sit in the "contains:" line too
        var named = found
        for id in base.matches(label.contains).ids { if let e = base[id] { named.append(e) } }
        if input.generic { named += base.matches(input.name).ids.compactMap { base[$0] } }
        let unsafe = profile.tags.filter { $0.hasPrefix("allergy_") || ["pku", "celiac", "sulfite_sensitive"].contains($0) }
        for tag in unsafe.sorted() {
            if let e = named.first(where: { $0.mattersFor.contains(tag) }) {
                let what = tag.replacingOccurrences(of: "allergy_", with: "").replacingOccurrences(of: "_", with: " ")
                return tag.hasPrefix("allergy_") ? "Avoid: \(what) allergy (\(e.name))" : "Avoid: \(what.uppercased() == "PKU" ? "PKU" : what) (\(e.name))"
            }
        }
        let text = " " + IngredientBase.words(input.name + " " + (input.ingredients ?? "")).joined(separator: " ") + " "
        for word in profile.words {
            let w = IngredientBase.words(word).joined(separator: " ")
            if !w.isEmpty, text.contains(" \(w) ") || text.contains(" \(w)s ") { return "Avoid: on your avoid list (\(word))" }
        }
        return nil
    }
}

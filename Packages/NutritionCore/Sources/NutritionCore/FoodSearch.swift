import Foundation

/// A food from anywhere: your own library, Open Food Facts, USDA. Pure data, so search/merge/rank is testable.
public struct FoodCandidate: Sendable, Equatable, Identifiable, Codable {
    public var id: String { localID?.uuidString ?? "\(source.rawValue):\(externalID ?? dedupeKey)" }
    public var localID: UUID?                 // set when it already lives in the library
    public var name: String
    public var brand: String
    public var barcode: String?
    public var externalID: String?
    public var source: FoodSource
    public var state: FoodState
    public var per100g: Nutrition
    public var servingGrams: Double
    public var servingLabel: String
    /// Cooked grams per raw gram (0 = unknown). With a known state this lets the food be weighed raw or cooked.
    public var cookedYield = 0.0
    /// Per 100 g, only what the source listed (absent = not listed).
    public var micros: NutrientAmounts = [:]
    /// Other ways to measure it that the source supplies (never the default serving or the 100 g fallback).
    public var servings: [Serving] = []
    /// Which database it came from (set by the index and the network parsers; nil for library foods).
    public var kind: FoodKind?
    public var category = ""
    /// The product's ingredient label, when the source sent one (network results; the cache keeps it).
    public var label: LabelDetail?
    // usage, for ranking
    public var isFavorite = false
    public var useCount = 0
    public var lastUsed: Date?

    public init(localID: UUID? = nil, name: String, brand: String = "", barcode: String? = nil, externalID: String? = nil,
                source: FoodSource, state: FoodState = .none, per100g: Nutrition, servingGrams: Double = 100,
                servingLabel: String = "100 g", cookedYield: Double? = nil, micros: NutrientAmounts = [:], isFavorite: Bool = false, useCount: Int = 0, lastUsed: Date? = nil) {
        self.localID = localID; self.name = name; self.brand = brand; self.barcode = barcode; self.externalID = externalID
        self.source = source; self.state = state; self.per100g = per100g; self.servingGrams = servingGrams
        self.servingLabel = servingLabel; self.micros = micros; self.isFavorite = isFavorite; self.useCount = useCount; self.lastUsed = lastUsed
        self.cookedYield = cookedYield ?? (state == .none ? 0 : (Cooking.defaultYield(for: name) ?? 0))
    }

    public var canSwitchPrep: Bool { state != .none && cookedYield > 0 }

    public var resolvedKind: FoodKind {
        if let kind { return kind }
        switch source {
        case .custom, .recipe: return .yours
        case .off: return .openFoodFacts
        case .restaurant: return .restaurant
        case .usda: return (barcode ?? "").isEmpty && brand.isEmpty ? .srLegacy : .branded
        }
    }
    /// A menu item published without a weight: nutrition is per item, so grams and ounces mean nothing for it.
    // a custom food with a brand, a real 100 g serving and a label like "1 bar" also reads as weightless (it only hides the g / oz units); store a flag if that ever matters.
    public var isWeightless: Bool { (resolvedKind == .restaurant || (source == .custom && !brand.isEmpty)) && serving.isWeightless }

    public var perServing: Nutrition { per100g.forGrams(servingGrams) }

    /// The default serving as a `Serving` (unit and quantity read back from the label).
    public var serving: Serving { Serving(label: servingLabel, grams: servingGrams) }
    /// What a first log uses: one serving, or 100 g when the source gave no serving at all.
    public var defaultPortion: Portion { serving.isPer100g ? Portion(.grams, 100) : Portion(.servings, 1) }
    public var resolvedServing: ResolvedServing { ResolvedServing(serving: serving, alternates: servings) }

    /// Same product regardless of where it came from: the barcode (UPC-A vs EAN-13 differ by a leading zero)
    /// and/or the normalised name + brand. Two foods are duplicates if either key matches.
    public var dedupeKeys: [String] {
        var keys = ["nm:" + FoodText.words(name).joined(separator: " ") + "|" + FoodText.words(brand).joined(separator: " ")]
        if let b = barcode?.trimmingCharacters(in: .whitespaces), !b.isEmpty { keys.append("bc:" + b.drop { $0 == "0" }) }
        return keys
    }
    public var dedupeKey: String { dedupeKeys.last! }
}

public enum FoodText {
    private static let numberWords: [String: String] = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "twelve": "12"]

    /// One spelling for search, used for both the indexed text and the query: lower case, no diacritics, no apostrophes ("McDonald's" = "mcdonalds"),
    /// "&" = "and", digits split from letters ("7up" = "7 up"), number words as digits ("seven up" = "7 up").
    public static func normalize(_ s: String) -> String {
        if s.utf8.allSatisfy({ $0 < 128 }) { return normalizeASCII(s) }       // almost every food name: no Unicode work needed
        var out = ""
        var last: Character = " "
        for ch in s.lowercased().folding(options: .diacriticInsensitive, locale: nil) {
            if ch == "'" || ch == "’" || ch == "`" { continue }
            if ch == "&" { out += " and "; last = " "; continue }
            if ch == "%" { out += " % "; last = " "; continue }
            guard ch.isLetter || ch.isNumber else { if last != " " { out.append(" "); last = " " }; continue }
            if last != " ", ch.isNumber != last.isNumber { out.append(" ") }
            out.append(ch); last = ch
        }
        return out.split(separator: " ").map { numberWords[String($0)] ?? String($0) }.joined(separator: " ")
    }

    /// `normalize` for ASCII text, byte by byte. Search calls it hundreds of times per keystroke.
    private static func normalizeASCII(_ s: String) -> String {
        var words: [String] = [], word: [UInt8] = []
        var wordIsNumber = false
        func end() {
            guard !word.isEmpty else { return }
            let w = String(decoding: word, as: UTF8.self)
            words.append(numberWords[w] ?? w); word.removeAll(keepingCapacity: true)
        }
        for var b in s.utf8 {
            if b == UInt8(ascii: "'") || b == UInt8(ascii: "`") { continue }
            if b == UInt8(ascii: "&") { end(); words.append("and"); continue }
            if b == UInt8(ascii: "%") { end(); words.append("%"); continue }
            if b >= UInt8(ascii: "A"), b <= UInt8(ascii: "Z") { b += 32 }
            let isNumber = b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9")
            guard isNumber || (b >= UInt8(ascii: "a") && b <= UInt8(ascii: "z")) else { end(); continue }
            if isNumber != wordIsNumber { end() }                              // digits split from letters
            word.append(b); wordIsNumber = isNumber
        }
        end()
        return words.joined(separator: " ")
    }

    /// Lowercased words with a light stem (plural s), so "chicken breasts" matches "Chicken breast".
    public static func words(_ s: String) -> [String] {
        (s.utf8.allSatisfy({ $0 < 128 }) ? s.lowercased() : s.lowercased().folding(options: .diacriticInsensitive, locale: nil))
            .split { !$0.isLetter && !$0.isNumber }
            .map { w -> String in
                var w = String(w)
                if w.count > 3, w.hasSuffix("ies") { w = String(w.dropLast(3)) + "y" }
                else if w.count > 3, w.hasSuffix("es"), w.hasSuffix("ches") || w.hasSuffix("shes") || w.hasSuffix("xes") { w = String(w.dropLast(2)) }
                else if w.count > 3, w.hasSuffix("s"), !w.hasSuffix("ss") { w = String(w.dropLast()) }
                return w
            }
    }
}

public enum FoodSearch {
    /// 0 = doesn't match the query. Higher = better text match.
    public static func textScore(_ c: FoodCandidate, query: String) -> Double {
        let q = FoodText.words(query)
        guard !q.isEmpty else { return 1 }
        let name = FoodText.words(c.name), hay = name + FoodText.words(c.brand)
        func has(_ t: String) -> Bool { hay.contains { $0 == t || $0.hasPrefix(t) } }
        guard q.allSatisfy(has) else { return 0 }
        if name == q { return 40 }
        if Array(name.prefix(q.count)) == q { return 30 }
        if q.allSatisfy({ t in name.contains { $0 == t } }) { return 22 }
        return 12
    }

    /// Merges library + online results into one ranked list: duplicates collapse (library entry wins, remote fills gaps),
    /// foods you've used or favorited come first, then by text match, source quality and recency.
    public static func merge(local: [FoodCandidate], remote: [FoodCandidate], query: String, now: Date = .now) -> [FoodCandidate] {
        var merged: [FoodCandidate] = []
        var index: [String: Int] = [:]                      // any dedupe key -> position in `merged`
        for c in local + remote {
            if let i = c.dedupeKeys.compactMap({ index[$0] }).first {
                if merged[i].barcode == nil { merged[i].barcode = c.barcode }
                if merged[i].externalID == nil { merged[i].externalID = c.externalID }
                for k in merged[i].dedupeKeys + c.dedupeKeys { index[k] = i }
            } else {
                merged.append(c)
                for k in c.dedupeKeys { index[k] = merged.count - 1 }
            }
        }
        func score(_ c: FoodCandidate) -> Double {
            let text = textScore(c, query: query)
            guard text > 0 else { return -1 }
            let used = c.isFavorite || c.useCount > 0
            var s = text + (used ? 100 : 0) + (c.isFavorite ? 50 : 0) + min(Double(c.useCount), 20) * 1.5
            if let d = c.lastUsed { s += max(0, 30 * (1 - now.timeIntervalSince(d) / (14 * 86400))) }
            switch c.source { case .custom, .recipe: s += 5; case .usda, .restaurant: s += 3; case .off: break }
            return s
        }
        return merged
            .map { ($0, score($0)) }.filter { $0.1 >= 0 }
            .sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// Empty query: your library by how much you use it.
    public static func recents(_ local: [FoodCandidate], now: Date = .now) -> [FoodCandidate] {
        merge(local: local.filter { $0.useCount > 0 || $0.isFavorite }, remote: [], query: "", now: now)
    }
}

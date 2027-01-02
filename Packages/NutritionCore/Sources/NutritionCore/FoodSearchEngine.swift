import Foundation

// MARK: query

public enum SearchIntent: Sendable, Equatable { case food, restaurant(chain: String), barcode(String) }

/// A search text after normalisation and intent detection.
public struct ParsedQuery: Sendable, Equatable {
    public var raw: String
    /// An amount typed in front ("2 eggs").
    public var quantity: QuantityQuery?
    /// Normalised words to match, lightly stemmed ("eggs" = "egg"); the chain's words are removed for a brand-led query.
    public var tokens: [String]
    /// The same words before stemming, for the FTS query (its own stemmer handles them).
    public var words: [String]
    public var intent: SearchIntent
    /// Extra spellings per word index (typo corrections), filled by the engine from the index vocabulary.
    public var corrections: [Int: [String]] = [:]
    public var isEmpty: Bool { tokens.isEmpty && intent == .food }
}

public enum QueryParser {
    /// Short forms people type, as whole phrases of normalised words.
    private static let aliasPairs: [(String, String)] = [
        ("mcd", "mcdonalds"), ("mcdonald", "mcdonalds"), ("mickey ds", "mcdonalds"), ("maccas", "mcdonalds"), ("bk", "burger king"), ("chickfila", "chick fil a"),
        ("cfa", "chick fil a"), ("chic fil a", "chick fil a"), ("tb", "taco bell"), ("dq", "dairy queen"), ("kentucky fried chicken", "kfc"), ("dunkin", "dunkin donuts"), ("panera", "panera bread"), ("panda", "panda express"), ("sbux", "starbucks"),
        ("pf changs", "p f changs"), ("711", "7 eleven"), ("jersey mikes", "jersey mikes subs"), ("jack in box", "jack in the box"), ("chilis grill", "chilis"),
        ("in n out", "in n out burger"), ("innout", "in n out burger"), ("pb", "peanut butter"), ("pbj", "peanut butter jelly sandwich"), ("pb and j", "peanut butter jelly sandwich"),
        ("oj", "orange juice"), ("evoo", "olive oil"), ("coke", "coca cola"), ("mt dew", "mountain dew"), ("mtn dew", "mountain dew"), ("mac n cheese", "macaroni and cheese"),
        ("mac and cheese", "macaroni and cheese"), ("yoghurt", "yogurt"), ("qp", "quarter pounder"), ("w", "with"), ("og", "original"), ("bbq", "barbecue"),
        ("sub", "submarine sandwich"), ("fries", "french fries"), ("soda", "cola"), ("pop tart", "pop tarts"), ("hashbrown", "hash brown"), ("hashbrowns", "hash brown"),
        ("cheeseburger", "cheeseburger"), ("blt", "bacon lettuce tomato sandwich"), ("pbr", "beer"), ("oatmeal", "oatmeal"), ("greek yoghurt", "greek yogurt"),
    ]
    static let aliases: [(from: [String], to: [String])] = aliasPairs.map { pair in
        (from: pair.0.split(separator: " ").map(String.init), to: pair.1.split(separator: " ").map(String.init))
    }
    private static let filler: Set<String> = ["a", "an", "the", "of", "from", "at", "some", "with", "and", "in", "on"]

    /// `chains` are the normalised names of the restaurant chains in the index ("mcdonalds", "burger king").
    public static func parse(_ text: String, chains: [String: String] = [:]) -> ParsedQuery {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter { !$0.isWhitespace }
        if digits.count >= 8, digits.count <= 14, digits.allSatisfy(\.isNumber) {
            return ParsedQuery(raw: text, quantity: nil, tokens: [], words: [], intent: .barcode(digits))
        }
        let quantity = QuantityQuery.parse(trimmed)
        var words = FoodText.normalize(quantity?.query ?? trimmed).split(separator: " ").map(String.init)
        // aliases, longest phrase first
        for alias in aliases.sorted(by: { $0.from.count > $1.from.count }) where alias.from != alias.to {
            var i = 0
            while i + alias.from.count <= words.count {
                if Array(words[i..<i + alias.from.count]) == alias.from, !(alias.from.count == 1 && Array(words[i...].prefix(alias.to.count)) == alias.to) {
                    words.replaceSubrange(i..<i + alias.from.count, with: alias.to); i += alias.to.count
                } else { i += 1 }
            }
        }
        // brand-led: the longest chain name that appears as a run of words
        var intent = SearchIntent.food
        let stemmed = words.map { FoodText.words($0).first ?? $0 }
        var best: (range: Range<Int>, chain: String)?
        for (norm, chain) in chains {
            let c = norm.split(separator: " ").map { FoodText.words(String($0)).first ?? String($0) }
            guard !c.isEmpty, c.count <= stemmed.count, c.count > (best?.range.count ?? 0) else { continue }
            for i in 0...(stemmed.count - c.count) where Array(stemmed[i..<i + c.count]) == c { best = (i..<i + c.count, chain); break }
        }
        if let best { intent = .restaurant(chain: best.chain); words.removeSubrange(best.range) }
        if words.count > 1 { words.removeAll(where: filler.contains) }
        words.removeAll { $0 == "%" }
        return ParsedQuery(raw: text, quantity: quantity, tokens: words.map { FoodText.words($0).first ?? $0 }, words: words, intent: intent)
    }
}

// MARK: typos

public enum Fuzzy {
    /// Damerau-Levenshtein distance (adjacent transpositions count once), stopping early past `limit`.
    public static func distance(_ a: String, _ b: String, limit: Int = 2) -> Int {
        let a = Array(a.unicodeScalars), b = Array(b.unicodeScalars)
        if abs(a.count - b.count) > limit { return limit + 1 }
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var prev2 = [Int](repeating: 0, count: b.count + 1), prev = Array(0...b.count), cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            var rowMin = cur[0]
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { cur[j] = min(cur[j], prev2[j - 2] + 1) }
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > limit { return limit + 1 }
            (prev2, prev, cur) = (prev, cur, prev2)
        }
        return prev[b.count]
    }

    /// Indexed words close to a mistyped one, most common first: one edit for words of 4+ letters, two for 8+.
    /// A word that is itself common in the index is left alone.
    public static func corrections(for word: String, vocab: [String: Int], isLast: Bool, max: Int = 3) -> [String] {
        guard word.count >= 4, !word.contains(where: \.isNumber) else { return [] }
        let own = vocab[word] ?? 0
        if own >= 5 { return [] }
        let limit = word.count >= 8 ? 2 : 1
        var found: [(String, Int, Int)] = []
        var prefixHits = 0
        for (term, docs) in vocab {
            if isLast, term.hasPrefix(word) { prefixHits += docs }
            guard docs >= Swift.max(3, own * 20), abs(term.count - word.count) <= limit, term.first == word.first || limit == 2 else { continue }
            let d = distance(word, term, limit: limit)
            if d >= 1, d <= limit { found.append((term, d, docs)) }
        }
        if isLast, prefixHits >= 5 { return [] }                               // still typing a real word
        return found.sorted { ($0.1, -$0.2) < ($1.1, -$1.2) }.prefix(max).map(\.0)
    }
}

// MARK: ranking

/// The weights of the ranking features. `tuned` was fitted by coordinate ascent on 70% of the golden set and checked on the other 30% (see FoodSearchEvalTests).
public struct RankWeights: Codable, Sendable, Equatable {
    public var text = 3.0, nameCover = 2.0, exact = 1.5, prefix = 1.0, brand = 1.0, trust = 1.0, complete = 0.5
    public var atwater = 1.0, personal = 3.0, staple = 1.5, junk = 2.0, bm25 = 0.5, intentMatch = 1.5
    /// Penalty per share of query words a food does not contain at all. Fixed, not tuned: a food missing a typed word must lose to one that has them all,
    /// whatever its other merits (the index stems "baconator" to "bacon", and partial matches are fetched when nothing has every word).
    public var missing = 6.0
    public init() {}
    public static let untuned = RankWeights()
    /// Coordinate ascent from `untuned` on the 150-query training split (objective: MRR + top-3 + half of top-1), 2 rounds to convergence.
    /// `exact` came out at 0 (a packaged food named exactly "Chicken Breast" should not beat the USDA entry); it is held at a small floor instead so an
    /// exact name still breaks ties. `personal` is not exercised by the golden set (no usage history there) and keeps its starting value.
    public static let tuned: RankWeights = {
        var w = RankWeights()
        w.text = 0.557; w.nameCover = 0.625; w.exact = 0.1; w.prefix = 0.25; w.brand = 1.1; w.trust = 0.75; w.complete = 0.45
        w.atwater = 0.25; w.personal = 3.0; w.staple = 4.5; w.junk = 2.0; w.bm25 = 0.344; w.intentMatch = 1.5
        return w
    }()

    public static let names = ["text", "nameCover", "exact", "prefix", "brand", "trust", "complete", "atwater", "personal", "staple", "junk", "bm25", "intentMatch", "missing"]
    /// The weights the tuner may move (everything but `missing`).
    public static let tunable = 13
    public subscript(i: Int) -> Double {
        get { [text, nameCover, exact, prefix, brand, trust, complete, atwater, personal, staple, junk, bm25, intentMatch, missing][i] }
        set {
            switch i {
            case 0: text = newValue; case 1: nameCover = newValue; case 2: exact = newValue; case 3: prefix = newValue; case 4: brand = newValue; case 5: trust = newValue
            case 6: complete = newValue; case 7: atwater = newValue; case 8: personal = newValue; case 9: staple = newValue; case 10: junk = newValue; case 11: bm25 = newValue
            case 12: intentMatch = newValue
            default: missing = newValue
            }
        }
    }
}

public enum FoodRanker {
    static let trust: [FoodKind: Double] = [.foundation: 1.0, .srLegacy: 0.95, .fndds: 0.85, .restaurant: 0.55, .branded: 0.6, .openFoodFacts: 0.35, .yours: 0.9]

    /// The feature vector, in `RankWeights.names` order. Penalties (atwater, junk) are positive here and subtracted by `score`.
    public static func features(_ r: FoodRow, query q: ParsedQuery, now: Date = .now) -> [Double] {
        features(r, name: FoodText.words(FoodText.normalize(r.name)), brand: FoodText.words(FoodText.normalize(r.brand)), query: q, now: now)
    }

    /// Pack sizes and food-service codes in a packaged food's name. Built once: a regex literal is recompiled every time it is evaluated.
    nonisolated(unsafe) private static let packCode = /\d\s?(?:z|oz|lb|ct|count|pk|pack|g)\b|\d\/\d|\bbulk\b|\bcase\b|\bCN\b|\[/.ignoresCase()

    /// `features` for a caller that already split the name and brand into words.
    static func features(_ r: FoodRow, name: [String], brand: [String], query q: ParsedQuery, now: Date) -> [Double] {
        var matched = 0.0, brandHits = 0.0, unmatched = 0.0
        var nameHit = Set<Int>()
        for (i, t) in q.tokens.enumerated() {
            let alts = [t] + (q.corrections[i] ?? [])
            var best = 0.0
            for (j, w) in name.enumerated() {
                var s = 0.0
                if w == t { s = 1 } else if w.hasPrefix(t), t.count >= 2 { s = 0.8 } else if alts.dropFirst().contains(where: { w == $0 || w.hasPrefix($0) || $0.hasPrefix(w) && w.count >= 4 }) { s = 0.7 }
                if s > best { best = s; nameHit.insert(j) }
            }
            if best == 0, brand.contains(where: { $0 == t || $0.hasPrefix(t) }) { best = 0.6; brandHits += 1 }
            if best == 0 { unmatched += 1 }
            matched += best
        }
        let n = Double(max(q.tokens.count, 1))
        let text = matched / n
        let cover = name.isEmpty ? 0 : Double(nameHit.count) / Double(name.count)
        let exact = !q.tokens.isEmpty && Set(name) == Set(q.tokens) ? 1.0 : 0
        let prefix = !q.tokens.isEmpty && name.count >= q.tokens.count && Set(name.prefix(q.tokens.count)) == Set(q.tokens) ? 1.0 : 0
        // intent: a brand-led query wants that chain's items; a plain food query wants a chain item only when it names one ("big mac")
        var intent = 0.0
        if case .restaurant(let chain) = q.intent {
            intent = r.brand.caseInsensitiveCompare(chain) == .orderedSame ? 1 : (r.kind == .restaurant ? 0 : -0.3)
        } else if r.kind == .restaurant {
            intent = exact == 1 || prefix == 1 ? 0 : -0.5
        }
        var complete = 0.0
        if r.kcal > 0 || r.protein + r.carbs + r.fat > 0 { complete += 0.4 }
        if r.servingKnown { complete += 0.4 }
        if r.hasMicros { complete += 0.2 }
        // Atwater: kcal should be about 4P + 4C + 9F. Past 15% off, the penalty grows to 1 at 50% off.
        let calc = 4 * r.protein + 4 * r.carbs + 9 * r.fat
        let off = abs(r.kcal - calc) / max(r.kcal, calc, 40)
        let atwater = r.kcal > 0 || calc > 0 ? min(1, max(0, (off - 0.15) / 0.35)) : 0
        var personal = 0.0
        if r.useCount > 0 {
            let days = r.lastUsed.map { max(0, now.timeIntervalSince($0) / 86_400) } ?? 60
            personal = min(1, log(1 + Double(r.useCount)) / log(21)) * exp(-days / 30) + 0.25              // any use at all keeps a floor
        }
        if r.isFavorite { personal += 0.3 }
        var junk = 0.0
        if name.count > 11 || r.name.count > 80 { junk += 0.4 }
        if r.kcal == 0, calc > 20 { junk += 0.6 }
        if r.kind != .restaurant, r.kcal > 905 || r.protein + r.carbs + r.fat > 102 { junk += 0.8 }      // a menu item with no weight carries per-item numbers on a nominal 100 g
        if r.kcal == 0, calc == 0, !name.contains(where: { ["water", "tea", "coffee", "diet", "zero", "salt", "seltzer", "sparkling"].contains($0) }) { junk += 0.5 }
        if r.name.unicodeScalars.filter({ $0.properties.isAlphabetic }).count < 3 { junk += 0.8 }
        if r.kind == .branded, r.name.firstMatch(of: packCode) != nil { junk += 0.4 }   // pack sizes and food-service codes in the name
        let bm = r.bm25Rank >= 0 ? 1 / (1 + Double(r.bm25Rank) / 25) : 0.5
        return [text, cover, exact, prefix, brandHits / n, trust[r.kind] ?? 0.5, complete, atwater, min(1.3, personal), r.prior, min(1, junk), bm, intent, unmatched / n]
    }

    public static func score(_ f: [Double], _ w: RankWeights) -> Double {
        var s = 0.0
        for i in f.indices { s += (i == 7 || i == 10 || i == 13 ? -1 : 1) * w[i] * f[i] }
        return s
    }
}

// MARK: results

public enum ResultGroup: String, Sendable, CaseIterable {
    case yours = "Yours", restaurants = "Restaurants", foods = "Foods", packaged = "Packaged"
    static func of(_ r: FoodRow) -> ResultGroup {
        if r.useCount > 0 || r.isFavorite || r.kind == .yours { return .yours }
        switch r.kind { case .restaurant: return .restaurants; case .branded, .openFoodFacts: return .packaged; default: return .foods }
    }
}

public enum NetworkState: Sendable, Equatable { case localOnly, loading, online, offline }

public struct SearchHit: Sendable, Identifiable {
    public var row: FoodRow
    public var score: Double
    public var group: ResultGroup
    /// Set for library foods and network results; index rows are decoded on demand with `FoodSearchEngine.food(for:)`.
    public var candidate: FoodCandidate?
    public var id: String { row.key }

    init(row: FoodRow, score: Double, group: ResultGroup, candidate: FoodCandidate?) { self.row = row; self.score = score; self.group = group; self.candidate = candidate }
    /// A hit for a whole food (what a network source returns).
    public init(_ c: FoodCandidate) {
        let row = LibrarySource.row(c)
        self.init(row: row, score: 0, group: .of(row), candidate: c)
    }
}

public struct SearchResults: Sendable {
    public var query: ParsedQuery
    /// Best first, across all groups (duplicates across sources collapsed).
    public var ranked: [SearchHit] = []
    public var network: NetworkState = .localOnly
    /// A barcode query's product, when it is known.
    public var barcodeHit: FoodCandidate?
    public var groups: [(group: ResultGroup, hits: [SearchHit])] {
        var order = ResultGroup.allCases
        if case .restaurant = query.intent { order = [.yours, .restaurants, .foods, .packaged] } else { order = [.yours, .foods, .restaurants, .packaged] }
        return order.compactMap { g in let h = ranked.filter { $0.group == g }; return h.isEmpty ? nil : (g, h) }
    }
}

// MARK: sources

public enum FoodSourceID: String, Sendable, CaseIterable { case recents, customFoods, localIndex, restaurants, usda, openFoodFacts }

/// One place foods come from. Local sources answer from memory or the on-device index; remote ones go to the network and may throw when offline.
/// (Named `FoodSearchSource` because `FoodSource` is the stored enum on a food.)
public protocol FoodSearchSource: Sendable {
    var id: FoodSourceID { get }
    var isRemote: Bool { get }
    func search(_ query: ParsedQuery, limit: Int) async throws -> [SearchHit]
}

/// Foods you have logged (Recents) or made (Custom Foods, recipes), from the library.
public struct LibrarySource: FoodSearchSource {
    public let id: FoodSourceID
    public let isRemote = false
    let items: [FoodCandidate]
    public init(recents library: [FoodCandidate]) { id = .recents; items = library.filter { ($0.useCount > 0 || $0.isFavorite) && $0.source != .custom && $0.source != .recipe } }
    public init(customFoods library: [FoodCandidate]) { id = .customFoods; items = library.filter { $0.source == .custom || $0.source == .recipe } }

    static func row(_ c: FoodCandidate) -> FoodRow {
        var r = FoodRow(key: c.id, kind: c.source == .custom || c.source == .recipe ? .yours : c.resolvedKind, name: c.name, brand: c.brand)
        r.kcal = c.per100g.kcal; r.protein = c.per100g.protein; r.carbs = c.per100g.carbs; r.fat = c.per100g.fat
        r.servingKnown = !c.serving.isPer100g; r.hasMicros = c.micros.count > 6; r.category = c.category
        r.useCount = c.useCount; r.lastUsed = c.lastUsed; r.isFavorite = c.isFavorite; r.servingGrams = c.servingGrams
        r.prior = StaplePrior.score(name: c.name, kind: r.kind, category: c.category)
        return r
    }
    public func search(_ q: ParsedQuery, limit: Int) async throws -> [SearchHit] { hits(q) }

    func hits(_ q: ParsedQuery) -> [SearchHit] {
        items.compactMap { c in
            let words = FoodText.words(FoodText.normalize(c.name + " " + c.brand))
            guard q.tokens.allSatisfy({ t in words.contains { $0 == t || $0.hasPrefix(t) } }) else { return nil }
            let row = Self.row(c)
            return SearchHit(row: row, score: 0, group: .of(row), candidate: c)
        }
    }
}

/// The on-device index: bundled USDA foods and everything cached from the network. `restaurants: true` is the chain-menu half of the same index.
public struct IndexSource: FoodSearchSource {
    public let id: FoodSourceID
    public let isRemote = false
    let index: LocalFoodIndex
    let kinds: [FoodKind]
    public init(index: LocalFoodIndex, restaurants: Bool = false) {
        self.index = index; id = restaurants ? .restaurants : .localIndex
        kinds = restaurants ? [.restaurant] : [.foundation, .srLegacy, .fndds, .branded, .openFoodFacts]
    }

    static func match(_ q: ParsedQuery, any: Bool = false) -> String {
        q.words.enumerated().map { i, w in
            let alts = (q.corrections[i] ?? []).map { "\"\($0)\"*" }
            let term = "\"\(w.replacingOccurrences(of: "\"", with: ""))\"*"
            return alts.isEmpty ? term : "(" + ([term] + alts).joined(separator: " OR ") + ")"
        }.joined(separator: any ? " OR " : " AND ")          // AND must be written out: FTS5 rejects an implicit AND next to a parenthesised group
    }

    public func search(_ q: ParsedQuery, limit: Int) async throws -> [SearchHit] { searchNow(q, limit: limit) }

    /// `partial`: when nothing here has every word, also return rows that have some of them.
    func searchNow(_ q: ParsedQuery, limit: Int, partial: Bool = true) -> [SearchHit] {
        var rows: [FoodRow] = []
        var chain: String?
        if case .restaurant(let c) = q.intent { chain = c }
        if id == .restaurants {
            guard !q.words.isEmpty else { return [] }                                         // just the chain's name: the menu is browsed, not searched
            if let chain { rows = index.candidates(match: Self.match(q), kinds: kinds, brand: chain, limit: limit) }
            if chain == nil || rows.isEmpty { rows += index.candidates(match: Self.match(q), kinds: kinds, limit: limit / 2) }   // other chains only when this one has nothing like it
        } else if !q.words.isEmpty {
            // generic foods and packaged foods are fetched separately so thousands of one kind can't crowd out the other
            rows = index.candidates(match: Self.match(q), kinds: [.foundation, .srLegacy, .fndds], limit: limit)
                + index.candidates(match: Self.match(q), kinds: [.branded, .openFoodFacts], limit: limit)
        }
        if partial, rows.count < 5, q.words.count > 1 { rows += index.candidates(match: Self.match(q, any: true), kinds: kinds, limit: 60) }   // partial matches when nothing has every word
        var seen = Set<String>()
        return rows.filter { seen.insert($0.key).inserted }.map { SearchHit(row: $0, score: 0, group: .of($0), candidate: nil) }
    }
}

// MARK: engine

/// Search across every source: normalise, detect intent, generate candidates (BM25 + typo corrections), score with weighted features,
/// collapse duplicates across sources, group. Local results come first; network sources are merged as they answer and cached in the index.
public final class FoodSearchEngine: Sendable {
    public let index: LocalFoodIndex?
    public let weights: RankWeights
    private let chainLookup: [String: String]

    public init(index: LocalFoodIndex?, weights: RankWeights = .tuned) {
        self.index = index; self.weights = weights
        chainLookup = Dictionary((index?.chains ?? []).map { (FoodText.normalize($0), $0) }, uniquingKeysWith: { a, _ in a })
    }

    public func parse(_ text: String) -> ParsedQuery {
        var q = QueryParser.parse(text, chains: chainLookup)
        if let index {
            let vocab = index.vocab
            for (i, w) in q.tokens.enumerated() {
                let c = Fuzzy.corrections(for: w, vocab: vocab, isLast: i == q.tokens.count - 1)
                if !c.isEmpty { q.corrections[i] = c }
            }
        }
        return q
    }

    /// Scores, dedupes and orders hits from any mix of sources.
    public func rank(_ hits: [SearchHit], query: ParsedQuery, now: Date = .now) -> [SearchHit] {
        // A menu line that many chains carry ("Coca Cola", "Goldfish Crackers") is a resold product, not a restaurant's own item:
        // unless the query names a chain, it is ranked as the low-value duplicate it is.
        // Names are split into words once per ranking: brands and menu sizes repeat a lot across a few hundred hits.
        var split: [String: [String]] = [:]
        func words(_ s: String) -> [String] {
            if let w = split[s] { return w }
            let w = FoodText.words(FoodText.normalize(s)); split[s] = w
            return w
        }
        /// A menu item's name without its size: "Coca Cola, Large" and "Coca Cola" are the same thing.
        func nameKey(_ name: String) -> String { words(name.split(separator: ",").first.map(String.init) ?? name).joined(separator: " ") }

        var sellers: [String: Set<String>] = [:]
        if query.intent == .food {
            for h in hits where h.row.kind == .restaurant { sellers[nameKey(h.row.name), default: []].insert(h.row.brand) }
        }
        var scored = hits.map { h -> SearchHit in
            var h = h
            h.score = FoodRanker.score(FoodRanker.features(h.row, name: words(h.row.name), brand: words(h.row.brand), query: query, now: now), weights)
            if h.row.kind == .restaurant, (sellers[nameKey(h.row.name)]?.count ?? 0) >= 3 { h.score -= weights.junk * 0.75 }
            h.group = .of(h.row)
            return h
        }
        scored.sort { ($0.score, $1.row.key) > ($1.score, $0.row.key) }
        // one result per cluster: same normalised name + brand, with calories within 3% (the best-scored one stays; yours always stays)
        var kept: [SearchHit] = [], clusters: [String: [Int]] = [:], keys = Set<String>()
        for h in scored {
            guard keys.insert(h.row.key).inserted else { continue }
            let key = words(h.row.name).joined(separator: " ") + "|" + words(h.row.brand).joined(separator: " ")
            let twin = clusters[key]?.first { i in
                let o = kept[i].row
                let near = abs(o.kcal - h.row.kcal) <= 0.03 * max(o.kcal, h.row.kcal, 1)
                let sameServing = o.servingGrams == 0 || h.row.servingGrams == 0 || abs(o.servingGrams - h.row.servingGrams) <= 0.03 * max(o.servingGrams, h.row.servingGrams)
                let sameProtein = abs(o.protein - h.row.protein) <= max(0.5, 0.03 * max(o.protein, h.row.protein))       // same calories, different recipe
                return near && sameServing && sameProtein
            }
            if twin != nil, h.group != .yours { continue }
            clusters[key, default: []].append(kept.count); kept.append(h)
        }
        return kept
    }

    /// The local answer: library + index, no network. This is the part that must stay fast.
    public func local(_ text: String, library: [FoodCandidate] = [], now: Date = .now, limit: Int = 150) -> SearchResults {
        let q = parse(text)
        var results = SearchResults(query: q)
        if case .barcode(let code) = q.intent {
            results.barcodeHit = library.first { ($0.barcode ?? "").drop { $0 == "0" } == code.drop { $0 == "0" } } ?? index?.food(barcode: code)
            return results
        }
        guard !q.tokens.isEmpty || q.intent != .food else { return results }
        results.ranked = rank(candidates(q, library: library, limit: limit), query: q, now: now)
        return results
    }

    /// Candidate generation only (every local source, unranked).
    func candidates(_ q: ParsedQuery, library: [FoodCandidate] = [], limit: Int = 150) -> [SearchHit] {
        var hits = LibrarySource(recents: library).hits(q) + LibrarySource(customFoods: library).hits(q)
        if let index {
            // partial matches only when the whole index has almost nothing with every word: "big mac" has one generic food and eight
            // menu items, and must not be padded with every "big" and every "mac"
            let full = IndexSource(index: index).searchNow(q, limit: limit, partial: false) + IndexSource(index: index, restaurants: true).searchNow(q, limit: limit, partial: false)
            hits += hits.count + full.count >= 5 ? full
                : IndexSource(index: index).searchNow(q, limit: limit) + IndexSource(index: index, restaurants: true).searchNow(q, limit: limit)
        }
        return hits
    }

    /// Adds network results to a local answer: they are cached in the index (so they work offline next time), then everything is re-ranked together.
    public func merge(_ results: SearchResults, remote: [FoodCandidate], now: Date = .now) -> SearchResults {
        index?.cache(remote, now: now)
        var out = results
        let hits = remote.map { c -> SearchHit in
            // a USDA result the bundled index already has (with its portions) is shown from the index
            let key = "\(c.source.rawValue):\(c.externalID ?? c.barcode ?? c.dedupeKey)"
            if let local = index?.food(key: key) { var row = LibrarySource.row(local); row.key = key; row.kind = local.resolvedKind; return SearchHit(row: row, score: 0, group: .of(row), candidate: local) }
            var row = LibrarySource.row(c); row.key = key
            return SearchHit(row: row, score: 0, group: .of(row), candidate: c)
        }
        out.ranked = rank(results.ranked + hits, query: results.query, now: now)
        return out
    }

    /// The full food behind a hit.
    public func food(for hit: SearchHit) -> FoodCandidate? { hit.candidate ?? index?.food(key: hit.row.key) }

    /// Local results at once, then one update per network source as it answers (after `debounce`, so fast typing does not hit the network).
    /// Cancelling the consuming task cancels the network work. With every network source failing the state ends as `.offline`.
    public func results(for text: String, library: [FoodCandidate], remote: [any FoodSearchSource], debounce: Duration = .milliseconds(250)) -> AsyncStream<SearchResults> {
        AsyncStream { continuation in
            let task = Task {
                var current = local(text, library: library)
                var searchable = current.query.tokens.joined().count >= 2
                if case .barcode = current.query.intent { searchable = current.barcodeHit == nil }
                guard !remote.isEmpty, searchable else { continuation.yield(current); continuation.finish(); return }
                current.network = .loading
                continuation.yield(current)
                try? await Task.sleep(for: debounce)
                guard !Task.isCancelled else { continuation.finish(); return }
                var failures = 0
                let query = current.query
                await withTaskGroup(of: [SearchHit]?.self) { group in
                    for source in remote { group.addTask { try? await source.search(query, limit: 25) } }
                    for await hits in group {
                        guard !Task.isCancelled else { break }
                        guard let hits else { failures += 1; continue }
                        current = merge(current, remote: hits.compactMap(\.candidate))
                        if case .barcode = current.query.intent, current.barcodeHit == nil { current.barcodeHit = hits.first?.candidate }
                        continuation.yield(current)
                    }
                }
                current.network = failures == remote.count ? .offline : .online
                if !Task.isCancelled { continuation.yield(current) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

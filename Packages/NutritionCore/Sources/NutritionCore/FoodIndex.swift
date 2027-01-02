import Foundation
import SQLite3

/// Where an indexed food came from. The order is also the source-trust order used in ranking.
public enum FoodKind: Int, Codable, Sendable, CaseIterable {
    case foundation = 0, srLegacy = 1, fndds = 2, restaurant = 3, branded = 4, openFoodFacts = 5, yours = 6
    public var isGeneric: Bool { self == .foundation || self == .srLegacy || self == .fndds }
    /// A packaged product with a barcode and a label serving (USDA Branded or Open Food Facts).
    public var isPackaged: Bool { self == .branded || self == .openFoodFacts }
}

/// The few columns ranking needs, read for every candidate; the full food is decoded only for the rows that are shown.
public struct FoodRow: Sendable, Equatable {
    public var rowid: Int64 = 0
    public var key: String
    public var kind: FoodKind
    public var name: String
    public var brand: String
    public var category = ""
    public var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0
    public var servingKnown = false
    public var hasMicros = false
    /// Staple-food prior, 0...1 (computed when the food is indexed).
    public var prior = 0.5
    /// Position in the BM25 order of the candidate query (0 = best); -1 when it did not come from the index.
    public var bm25Rank = -1
    // usage, for foods in your library
    public var useCount = 0
    public var lastUsed: Date?
    public var isFavorite = false
    public var servingGrams = 0.0

    public init(key: String, kind: FoodKind, name: String, brand: String = "") { self.key = key; self.kind = kind; self.name = name; self.brand = brand }
}

/// One line of the bundled data file, or a food fetched from a network source, ready to index.
public struct IndexedFood: Sendable {
    public var row: FoodRow
    public var barcode: String
    /// A menu item's name without its size ("French Fries") and the size ("Medium"); empty for everything else.
    public var group = ""
    public var variant = ""
    /// The stored payload: a bundle line (format 0) or an encoded `FoodCandidate` (format 1).
    public var payload: String
    public var format: Int
}

public struct BundledSource: Codable, Sendable, Equatable {
    public var name: String; public var detail: String; public var license: String; public var url: String
    /// The year the data describes, when the source is a snapshot of one year (chain menus).
    public var year: Int?
}

/// The bundled food data file: public-domain USDA FoodData Central (Foundation, SR Legacy, FNDDS, selected Branded) and, when present, chain menus.
/// Raw-deflate JSON lines: a header, then one food per line. Built by `tools/data/build_foods.py` into `tools/data/foods.bin`; the app ships
/// the index made from it (`App/Resources/foods.sqlite`), not this file.
public enum BundledFoods {
    public struct Header: Codable, Sendable { public var version: Int; public var micros: [String]; public var sources: [BundledSource]; public var count: Int }

    public static func lines(_ url: URL) throws -> (header: Header, rows: [Substring]) {
        let data = try (try Data(contentsOf: url) as NSData).decompressed(using: .zlib) as Data
        let text = String(decoding: data, as: UTF8.self)
        var rows = text.split(separator: "\n", omittingEmptySubsequences: true)
        let header = try JSONDecoder().decode(Header.self, from: Data(rows.removeFirst().utf8))
        return (header, rows)
    }

    static func array(_ line: some StringProtocol) -> [Any]? { (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [Any] }
    private static func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

    /// The columns of a bundle line, without building the whole food.
    static func indexed(_ line: Substring) -> IndexedFood? {
        guard let a = array(line), a.count >= 9, let k = (a[0] as? NSNumber)?.intValue, let kind = FoodKind(rawValue: k),
              let id = a[1] as? String, let name = a[2] as? String, let core = a[5] as? [Any], core.count >= 4 else { return nil }
        var row = FoodRow(key: key(id), kind: kind, name: name, brand: (a[3] as? String) ?? "")
        row.category = (a[4] as? String) ?? ""
        row.kcal = num(core[0]) ?? 0; row.protein = num(core[1]) ?? 0; row.carbs = num(core[2]) ?? 0; row.fat = num(core[3]) ?? 0
        if kind.isPackaged { let s = a[6] as? [Any]; row.servingKnown = (num(s?.first) ?? 0) > 0 }
        else { row.servingKnown = !((a[6] as? [Any]) ?? []).isEmpty }
        row.hasMicros = ((a[7] as? [Any])?.count ?? 0) > 6
        row.prior = StaplePrior.score(name: name, kind: kind, category: row.category)
        var f = IndexedFood(row: row, barcode: kind.isPackaged ? ((a[8] as? String) ?? "") : "", payload: String(line), format: 0)
        if let extra = a[8] as? [Any], extra.count >= 2 { f.group = (extra[0] as? String) ?? ""; f.variant = (extra[1] as? String) ?? "" }
        return f
    }

    /// The index key of a bundle line's id: "usda:<fdcId>", "menustat:ms…" or, in the grocery database, "off:<barcode>" for Open Food Facts rows
    /// (the same keys the network cache uses, so a product found online yesterday and the same product shipped today are one row).
    static func key(_ id: String) -> String {
        if id.hasPrefix("ms") { return "menustat:" + id }
        if id.hasPrefix("off") { return "off:" + id.dropFirst(3) }
        return "usda:" + id
    }

    /// The whole food from a bundle line.
    static func candidate(_ line: String, micros names: [String]) -> FoodCandidate? {
        guard let a = array(line), a.count >= 9, let k = (a[0] as? NSNumber)?.intValue, let kind = FoodKind(rawValue: k),
              let id = a[1] as? String, let name = a[2] as? String, let core = (a[5] as? [Any])?.map({ num($0) ?? 0 }), core.count >= 9 else { return nil }
        let per100 = Nutrition(kcal: core[0], protein: core[1], carbs: core[2], fat: core[3], fiber: core[4], sugar: core[5], sodiumMg: core[6], satFat: core[7], cholesterolMg: core[8])
        var facts = ServingFacts(kcalPer100g: core[0])
        var barcode: String?
        if kind.isPackaged {
            let s = (a[6] as? [Any]) ?? []
            facts.labelSize = s.count > 0 ? num(s[0]) : nil; facts.labelUnit = s.count > 1 ? s[1] as? String : nil; facts.household = s.count > 2 ? s[2] as? String : nil
            barcode = (a[8] as? String).flatMap { $0.isEmpty ? nil : $0 }
        } else {
            facts.portions = ((a[6] as? [Any]) ?? []).compactMap { p in
                guard let p = p as? [Any], p.count >= 6, let g = num(p[4]) else { return nil }
                return FoodPortionInfo(amount: num(p[0]), unit: p[1] as? String, modifier: p[2] as? String, text: p[3] as? String, gramWeight: g, rank: (p[5] as? NSNumber)?.intValue ?? 0)
            }
        }
        var micros: NutrientAmounts = [:]
        for (i, v) in ((a[7] as? [Any]) ?? []).enumerated() where i < names.count { if let v = num(v) { micros[names[i]] = v } }
        var resolved = ServingResolver.resolve(facts)
        // a menu item the chain published without a weight: nutrition is per item, and the item is the only unit
        if kind == .restaurant, resolved.serving.isPer100g, let label = (((a[6] as? [Any])?.first as? [Any])?[3] as? String), !label.isEmpty {
            resolved = ResolvedServing(serving: .weightless(label), alternates: [])
        }
        let isOFF = id.hasPrefix("off")
        var c = FoodCandidate(name: name, brand: (a[3] as? String) ?? "", barcode: barcode, externalID: isOFF ? String(id.dropFirst(3)) : id,
                              source: id.hasPrefix("ms") ? .restaurant : isOFF ? .off : .usda,
                              state: kind.isGeneric ? Cooking.guessState(from: name) : .none, per100g: per100,
                              servingGrams: resolved.serving.grams, servingLabel: resolved.serving.label, micros: micros)
        c.servings = resolved.alternates
        c.kind = kind; c.category = (a[4] as? String) ?? ""
        return c
    }
}

/// How likely a database entry is the everyday version of its food: "Egg, whole, raw, fresh" over "Egg, whole, dried, stabilized, glucose reduced".
public enum StaplePrior {
    private static let plain: Set<String> = ["raw", "fresh", "whole", "plain", "cooked", "nfs", "regular", "ns"]
    private static let odd: Set<String> = ["babyfood", "infant", "dehydrated", "powder", "powdered", "dried", "canned", "frozen", "imitation", "substitute", "industrial",
                                           "school", "usda", "commodity", "alaska", "native", "formula", "concentrate", "unprepared", "mix", "stabilized", "freeze", "glucose",
                                           "restaurant", "fast", "toddler", "supplement", "puerto", "rican", "navajo", "hopi", "apache", "shoshone", "desalted", "pickled"]
    public static func score(name: String, kind: FoodKind, category: String) -> Double {
        guard kind.isGeneric else { return 0.5 }
        let words = FoodText.words(name)
        var s = 0.55
        if words.contains(where: plain.contains) { s += 0.2 }
        s -= 0.25 * Double(min(2, words.filter(odd.contains).count))
        s -= 0.04 * Double(max(0, name.split(separator: ",").count - 3))          // long comma chains are specialised entries
        if category == "Baby Foods" || category == "Fast Foods" || category == "Restaurant Foods" || category.hasPrefix("Baby") || category.contains("Formula") { s -= 0.3 }
        if kind == .fndds { s += 0.05 }                                           // foods as people report eating them
        return min(1, max(0, s))
    }
}

/// The on-device food index: SQLite with an FTS5 table (SwiftData has no full-text search). In the app it is two files: the prebuilt
/// index shipped in the bundle (`init(readOnly:)`, never written) and, layered over it as `base`, a small writable one that holds the
/// foods fetched from a network source. Reads answer from both.
public final class LocalFoodIndex: @unchecked Sendable {
    private var db: OpaquePointer?
    private let base: LocalFoodIndex?
    /// False for the writable cache; true for a prebuilt file (the bundled foods, the grocery database).
    private let readOnly: Bool
    /// Kinds of the layer below that this layer replaces (the grocery database replaces the bundle's few branded foods).
    private var hiding: Set<FoodKind>
    private let lock = NSLock()
    private var microNames: [String] = []
    private var vocabulary: [String: Int]?
    private var chainNames: [String]?
    public private(set) var sources: [BundledSource] = []
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// A writable index; `path` nil = in memory (tests). `base` is the prebuilt index it adds to.
    public init(path: String? = nil, base: LocalFoodIndex? = nil) throws {
        self.base = base; readOnly = false; hiding = []
        guard sqlite3_open_v2(path ?? ":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw IndexError.open }
        try exec("""
            PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;
            CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT);
            CREATE TABLE IF NOT EXISTS food(id INTEGER PRIMARY KEY, key TEXT UNIQUE, kind INT, name TEXT, brand TEXT, category TEXT, barcode TEXT,
                kcal REAL, p REAL, c REAL, f REAL, serving INT, micros INT, prior REAL, grp TEXT, variant TEXT, bundled INT, format INT, payload TEXT, fetched REAL);
            CREATE INDEX IF NOT EXISTS food_barcode ON food(barcode) WHERE barcode != '';
            CREATE INDEX IF NOT EXISTS food_chain ON food(brand, category) WHERE kind = 3;
            CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(name, brand, tokenize='porter unicode61 remove_diacritics 2');
            CREATE TABLE IF NOT EXISTS word(term TEXT PRIMARY KEY, docs INT) WITHOUT ROWID;
            """)
        readMeta()
    }

    /// A prebuilt index: read-only and immutable (no journal, no locks, nothing is ever written beside it). The bundled foods have no
    /// `base`; the grocery database (tools/fooddb) sits over them and `hiding` the bundle's branded foods, which it has newer copies of
    /// (unless it is the trimmed app copy, which leaves those products out instead).
    public init(readOnly path: String, base: LocalFoodIndex? = nil, hiding: Set<FoodKind> = []) throws {
        self.base = base; readOnly = true; self.hiding = hiding
        guard sqlite3_open_v2(URL(fileURLWithPath: path).absoluteString + "?immutable=1", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              (Int(meta("bundle") ?? "") ?? 0) > 0 else { throw IndexError.open }  // opening is lazy: reading the version proves it is the index
        // the trimmed copy that ships in the app leaves out what the bundle already has, so the bundle's rows stay visible under it
        if meta("trimmed") == "1" { self.hiding = [] }
        readMeta()
    }

    private func readMeta() {
        microNames = (meta("micros") ?? "").split(separator: ",").map(String.init)
        let own = (meta("sources").flatMap { try? JSONDecoder().decode([BundledSource].self, from: Data($0.utf8)) }) ?? []
        sources = (base?.sources ?? []) + own.filter { !(base?.sources ?? []).contains($0) }
    }
    /// The version of the grocery database layered in, if one is (nil = only the bundled foods).
    public var groceryVersion: Int? {
        if meta("layer") == "grocery" { return Int(meta("bundle") ?? "") }
        return base?.groceryVersion
    }
    deinit { sqlite3_close_v2(db) }

    public enum IndexError: Error { case open, sql(String) }

    // MARK: plumbing

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else { let m = err.map { String(cString: $0) } ?? "?"; sqlite3_free(err); throw IndexError.sql(m) }
    }
    private func prepare(_ sql: String) throws -> OpaquePointer {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw IndexError.sql(String(cString: sqlite3_errmsg(db))) }
        return s
    }
    private func bind(_ s: OpaquePointer, _ values: [Any?]) {
        for (i, v) in values.enumerated() {
            let n = Int32(i + 1)
            switch v {
            case let v as String: sqlite3_bind_text(s, n, v, -1, Self.transient)
            case let v as Int: sqlite3_bind_int64(s, n, Int64(v))
            case let v as Int64: sqlite3_bind_int64(s, n, v)
            case let v as Double: sqlite3_bind_double(s, n, v)
            case let v as Bool: sqlite3_bind_int64(s, n, v ? 1 : 0)
            default: sqlite3_bind_null(s, n)
            }
        }
    }
    private func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    private func query<T>(_ sql: String, _ values: [Any?] = [], _ read: (OpaquePointer) -> T) -> [T] {
        lock.lock(); defer { lock.unlock() }
        guard let s = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(s) }
        bind(s, values)
        var out: [T] = []
        while sqlite3_step(s) == SQLITE_ROW { out.append(read(s)) }
        return out
    }
    private func meta(_ k: String) -> String? { query("SELECT v FROM meta WHERE k = ?", [k]) { self.text($0, 0) }.first }

    // MARK: writing

    public var count: Int { (query("SELECT count(*) FROM food") { Int(sqlite3_column_int64($0, 0)) }.first ?? 0) + (base?.count ?? 0) }
    /// The version of the data file the prebuilt index was made from.
    public var bundleVersion: Int { base?.bundleVersion ?? Int(meta("bundle") ?? "") ?? 0 }
    /// The menu year of the bundled chain menus ("menu data from 2018").
    public var menuDataYear: Int? { sources.lazy.compactMap(\.year).first }

    /// Indexes the data file into this (new, empty) index: how the prebuilt index is made, see `test_buildBundledIndex`.
    @discardableResult
    public func loadBundle(from url: URL) throws -> Int {
        let (header, rows) = try BundledFoods.lines(url)
        let foods = rows.compactMap(BundledFoods.indexed)
        try insert(foods, bundled: true)
        lock.lock(); defer { lock.unlock() }
        microNames = header.micros; sources = header.sources
        let s = try prepare("INSERT OR REPLACE INTO meta(k, v) VALUES (?, ?)")
        defer { sqlite3_finalize(s) }
        for (k, v) in [("bundle", String(header.version)), ("micros", header.micros.joined(separator: ",")),
                       ("sources", String(decoding: (try? JSONEncoder().encode(header.sources)) ?? Data(), as: UTF8.self))] {
            sqlite3_reset(s); bind(s, [k, v]); sqlite3_step(s)
        }
        return foods.count
    }

    /// Makes the file fit to ship read-only: one segment per FTS index, no write-ahead log, no free pages.
    public func compact() throws {
        lock.lock(); defer { lock.unlock() }
        try exec("INSERT INTO fts(fts) VALUES('optimize'); PRAGMA journal_mode=DELETE; VACUUM;")
    }

    private func has(key: String) -> Bool { !query("SELECT 1 FROM food WHERE key = ?", [key]) { _ in 1 }.isEmpty || base?.has(key: key) == true }

    /// Every food cached from the network (moving an older index's cache into a new one).
    public func cachedFoods() -> [FoodCandidate] {
        query("SELECT payload FROM food WHERE bundled = 0 AND format = 1") { try? JSONDecoder().decode(FoodCandidate.self, from: Data(self.text($0, 0).utf8)) }.compactMap { $0 }
    }

    /// Caches foods fetched from a network source so they are found offline next time. Bundled rows are never replaced (they carry the portions).
    public func cache(_ candidates: [FoodCandidate], now: Date = .now) {
        let foods = candidates.compactMap { c -> IndexedFood? in
            guard c.localID == nil, c.source == .usda || c.source == .off, let id = c.externalID ?? c.barcode,
                  let data = try? JSONEncoder().encode(c) else { return nil }
            let kind = c.resolvedKind
            guard base?.has(key: "\(c.source.rawValue):\(id)") != true else { return nil }
            var row = FoodRow(key: "\(c.source.rawValue):\(id)", kind: kind, name: c.name, brand: c.brand)
            row.category = c.category; row.kcal = c.per100g.kcal; row.protein = c.per100g.protein; row.carbs = c.per100g.carbs; row.fat = c.per100g.fat
            row.servingKnown = !c.serving.isPer100g; row.hasMicros = c.micros.count > 6
            row.prior = StaplePrior.score(name: c.name, kind: kind, category: c.category)
            return IndexedFood(row: row, barcode: c.barcode ?? "", payload: String(decoding: data, as: UTF8.self), format: 1)
        }
        try? insert(foods, bundled: false, now: now)
    }

    func insert(_ foods: [IndexedFood], bundled: Bool, now: Date = .now) throws {
        guard !foods.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN")
        let find = try prepare("SELECT id, bundled, serving FROM food WHERE key = ?")
        let add = try prepare("INSERT INTO food(key, kind, name, brand, category, barcode, kcal, p, c, f, serving, micros, prior, grp, variant, bundled, format, payload, fetched) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)")
        let addText = try prepare("INSERT INTO fts(rowid, name, brand) VALUES (?, ?, ?)")
        let drop = try prepare("DELETE FROM food WHERE id = ?"), dropText = try prepare("DELETE FROM fts WHERE rowid = ?")
        let addWord = try prepare("INSERT INTO word(term, docs) VALUES (?, ?) ON CONFLICT(term) DO UPDATE SET docs = docs + excluded.docs")
        defer { for s in [find, add, addText, drop, dropText, addWord] { sqlite3_finalize(s) } }
        var words: [String: Int] = [:]
        for f in foods {
            if !bundled {                                                 // a refetched food replaces its cached copy; a bundled one stays
                sqlite3_reset(find); bind(find, [f.row.key])
                if sqlite3_step(find) == SQLITE_ROW {
                    if sqlite3_column_int64(find, 1) == 1 { continue }
                    if sqlite3_column_int64(find, 2) == 1, !f.row.servingKnown { continue }   // a copy without a serving (Open Food Facts' fallback search) never replaces one that has it
                    let id = sqlite3_column_int64(find, 0)
                    for s in [drop, dropText] { sqlite3_reset(s); bind(s, [id]); sqlite3_step(s) }
                }
            }
            sqlite3_reset(add)
            bind(add, [f.row.key, f.row.kind.rawValue, f.row.name, f.row.brand, f.row.category, f.barcode, f.row.kcal, f.row.protein, f.row.carbs, f.row.fat,
                       f.row.servingKnown, f.row.hasMicros, f.row.prior, f.group, f.variant, bundled, f.format, f.payload, now.timeIntervalSince1970])
            guard sqlite3_step(add) == SQLITE_DONE else { continue }      // a duplicate key in the bundle: first one wins
            sqlite3_reset(addText)
            let name = FoodText.normalize(f.row.name), brand = FoodText.normalize(f.row.brand)
            bind(addText, [sqlite3_last_insert_rowid(db), name, brand])
            sqlite3_step(addText)
            for w in Set(FoodText.words(name) + FoodText.words(brand)) where w.count >= 3 { words[w, default: 0] += 1 }
        }
        for (w, n) in words { sqlite3_reset(addWord); bind(addWord, [w, n]); sqlite3_step(addWord) }
        try exec("COMMIT")
        vocabulary = nil; chainNames = nil
    }

    // MARK: reading

    private static let columns = "food.id, key, kind, food.name, food.brand, category, kcal, p, c, f, serving, micros, prior"
    private func row(_ s: OpaquePointer) -> FoodRow {
        var r = FoodRow(key: text(s, 1), kind: FoodKind(rawValue: Int(sqlite3_column_int64(s, 2))) ?? .branded, name: text(s, 3), brand: text(s, 4))
        r.rowid = sqlite3_column_int64(s, 0); r.category = text(s, 5)
        r.kcal = sqlite3_column_double(s, 6); r.protein = sqlite3_column_double(s, 7); r.carbs = sqlite3_column_double(s, 8); r.fat = sqlite3_column_double(s, 9)
        r.servingKnown = sqlite3_column_int64(s, 10) == 1; r.hasMicros = sqlite3_column_int64(s, 11) == 1; r.prior = sqlite3_column_double(s, 12)
        return r
    }

    /// Candidates for an FTS5 `match` expression, best BM25 first (name weighted over brand), optionally limited to some kinds or one brand.
    public func candidates(match: String, kinds: [FoodKind]? = nil, brand: String? = nil, limit: Int) -> [FoodRow] {
        // the two files' BM25 scores are compared as they are, though each is computed over its own (very different size) corpus.
        // Fine while the cache is a few hundred foods; if cached foods rank oddly, score both against the base's term statistics.
        let scored = layered(match: match, kinds: kinds, brand: brand, limit: limit).sorted { $0.score < $1.score }
        var out = scored.map(\.row)
        for i in out.indices { out[i].bm25Rank = i }
        return out
    }

    /// This file's matches and every layer's below it. Cached rows always stay in (a tiny corpus scores near zero and would be cut behind
    /// the bundle's 150 matches, losing a food found online yesterday), so the cache adds at most 25; prebuilt layers add their own `limit`.
    private func layered(match: String, kinds: [FoodKind]?, brand: String?, limit: Int) -> [(row: FoodRow, score: Double)] {
        let own = scored(match: match, kinds: kinds, brand: brand, limit: limit)
        guard let base else { return own }
        let below = hiding.isEmpty ? kinds : (kinds ?? FoodKind.allCases).filter { !hiding.contains($0) }
        return (readOnly ? Array(own) : Array(own.prefix(25))) + base.layered(match: match, kinds: below, brand: brand, limit: limit)
    }

    private func scored(match: String, kinds: [FoodKind]?, brand: String?, limit: Int) -> [(row: FoodRow, score: Double)] {
        var sql = "SELECT \(Self.columns), bm25(fts, 10.0, 4.0) FROM fts JOIN food ON food.id = fts.rowid WHERE fts MATCH ?"
        var values: [Any?] = [match]
        if let kinds { sql += " AND kind IN (\(kinds.map { String($0.rawValue) }.joined(separator: ",")))" }
        if let brand { sql += " AND food.brand = ? COLLATE NOCASE"; values.append(brand) }
        sql += " ORDER BY bm25(fts, 10.0, 4.0) LIMIT \(limit)"
        return query(sql, values) { (self.row($0), sqlite3_column_double($0, 13)) }
    }

    /// Every indexed row (tests and the eval harness; the app never needs them all).
    public func allRows() -> [FoodRow] { (base?.allRows() ?? []) + query("SELECT \(Self.columns) FROM food") { self.row($0) } }

    /// The full food for a row key.
    public func food(key: String) -> FoodCandidate? {
        if !readOnly, let hit = base?.food(key: key) { return hit }
        let own = query("SELECT format, payload, kind, category FROM food WHERE key = ?", [key]) { s -> FoodCandidate? in
            let payload = self.text(s, 1)
            if sqlite3_column_int64(s, 0) == 0 { return BundledFoods.candidate(payload, micros: self.microNames) }
            guard var c = try? JSONDecoder().decode(FoodCandidate.self, from: Data(payload.utf8)) else { return nil }
            c.kind = FoodKind(rawValue: Int(sqlite3_column_int64(s, 2))); c.category = self.text(s, 3)
            return c
        }.first ?? nil
        if readOnly, own == nil { return base?.food(key: key) }
        return own
    }

    /// The product for a scanned barcode. Leading zeros never matter (UPC-A 0123… = EAN-13 00123…), and an 8-digit UPC-E is also tried
    /// as the UPC-A it stands for. The grocery database stores barcodes without leading zeros (an indexed lookup) and lists other package
    /// sizes of a product as aliases of its row.
    public func food(barcode: String) -> FoodCandidate? {
        let codes = GTIN.lookupKeys(barcode)
        guard !codes.isEmpty else { return nil }
        if !readOnly, let hit = base?.food(barcode: barcode) { return hit }
        for code in codes {
            var keys = query("SELECT key FROM food WHERE barcode = ? AND barcode != '' LIMIT 1", [code]) { self.text($0, 0) }
            if keys.isEmpty { keys = query("SELECT food.key FROM alias JOIN food ON food.barcode = alias.target WHERE alias.barcode = ? AND food.barcode != '' LIMIT 1", [code]) { self.text($0, 0) } }
            if keys.isEmpty { keys = query("SELECT key FROM food WHERE barcode != '' AND ltrim(barcode, '0') = ? LIMIT 1", [code]) { self.text($0, 0) } }
            if let hit = keys.first.flatMap(food(key:)) { return hit }
        }
        return readOnly ? base?.food(barcode: barcode) : nil
    }

    // MARK: label

    /// nil for a food with no label (a generic food, a restaurant item) or an older database without it.
    public func labelDetail(key: String) -> LabelDetail? {
        let sql = "SELECT detail.ingredients, detail.additives, detail.nova FROM detail JOIN food USING(id) WHERE key = ?"
        var own = query(sql, [key]) { s in
            LabelDetail(ingredients: self.inflated(s, 0), additives: self.text(s, 1).split(separator: ",").map(String.init),
                        nova: sqlite3_column_type(s, 2) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, 2)))
        }.first
        if own == nil {      // a database built before additives and NOVA were kept
            own = query("SELECT detail.ingredients FROM detail JOIN food USING(id) WHERE key = ?", [key]) { LabelDetail(ingredients: self.inflated($0, 0)) }.first
        }
        return own ?? base?.labelDetail(key: key)
    }

    /// The label for a food the app is showing: what came with it, else the database row with its id or barcode.
    public func labelDetail(for food: FoodCandidate) -> LabelDetail? {
        if let l = food.label { return l }
        func find(_ c: FoodCandidate?) -> LabelDetail? {
            guard let c else { return nil }
            if let l = c.label { return l }
            guard let id = c.externalID, !id.isEmpty else { return nil }
            for key in ["\(c.source.rawValue):\(id)", "usda:\(id)", "off:\(id)", "off:\(id.hasPrefix("off") ? String(id.dropFirst(3)) : id)"] {
                if let l = labelDetail(key: key) ?? self.food(key: key)?.label { return l }
            }
            return nil
        }
        if let l = find(food) { return l }
        guard let code = food.barcode, !code.isEmpty else { return nil }
        return find(self.food(barcode: code))
    }

    private func inflated(_ s: OpaquePointer, _ i: Int32) -> String? {
        guard let bytes = sqlite3_column_blob(s, i) else { return nil }
        let data = NSData(bytes: bytes, length: Int(sqlite3_column_bytes(s, i)))
        return (try? data.decompressed(using: .zlib)).map { String(decoding: $0 as Data, as: UTF8.self) }   // .zlib here is raw deflate
    }

    /// Every indexed word (lightly stemmed, as `FoodText.words` gives it) with the number of foods it appears in. Used for typo correction.
    public var vocab: [String: Int] {
        if let v = (lock.withLock { vocabulary }) { return v }
        let v = Dictionary(query("SELECT term, docs FROM word") { (self.text($0, 0), Int(sqlite3_column_int64($0, 1))) }, uniquingKeysWith: +)
            .merging(base?.vocab ?? [:], uniquingKeysWith: +)
        lock.withLock { vocabulary = v }
        return v
    }

    // MARK: restaurants

    /// Chains with menu items, most items first.
    public var chains: [String] {
        if let base { return base.chains }                                        // chain menus are only in the prebuilt index
        if let c = (lock.withLock { chainNames }) { return c }
        let c = query("SELECT brand FROM food WHERE kind = 3 AND brand != '' GROUP BY brand ORDER BY count(*) DESC") { self.text($0, 0) }
        lock.withLock { chainNames = c }
        return c
    }
    public func menuCategories(chain: String) -> [(name: String, count: Int)] {
        if let base { return base.menuCategories(chain: chain) }
        return query("SELECT category, count(DISTINCT CASE WHEN grp = '' THEN name ELSE grp END) FROM food WHERE kind = 3 AND brand = ? GROUP BY category ORDER BY category", [chain]) {
            (self.text($0, 0), Int(sqlite3_column_int64($0, 1)))
        }
    }
    /// A chain's items in one category; sizes of the same item share a `group`.
    public func menuItems(chain: String, category: String) -> [MenuItem] {
        if let base { return base.menuItems(chain: chain, category: category) }
        let rows = query("SELECT key, name, grp, variant, kcal, serving FROM food WHERE kind = 3 AND brand = ? AND category = ? ORDER BY name", [chain, category]) {
            (key: self.text($0, 0), name: self.text($0, 1), group: self.text($0, 2), variant: self.text($0, 3))
        }
        var items: [MenuItem] = [], at: [String: Int] = [:]
        for r in rows {
            let name = r.group.isEmpty ? r.name : r.group
            if let i = at[name] { items[i].sizes.append(.init(label: r.variant, key: r.key)) }
            else { at[name] = items.count; items.append(MenuItem(name: name, sizes: [.init(label: r.variant, key: r.key)])) }
        }
        for i in items.indices where items[i].sizes.count > 1 { items[i].sizes.sort { Self.sizeRank($0.label) < Self.sizeRank($1.label) } }
        return items
    }

    /// Smallest first: "Mini", "Small", "Medium", "Large" instead of the alphabetical "Large", "Medium", "Mini", "Small".
    /// Sizes given as a number ("12 fl oz cup", "6 Piece") go by the number; labels it does not know keep their order after the rest.
    static func sizeRank(_ label: String) -> (Int, Double) {
        let l = label.lowercased()
        let words: [(String, Int)] = [("kid", 0), ("kids", 0), ("junior", 0), ("jr", 0), ("mini", 1), ("snack", 1), ("half", 2), ("small", 3), ("regular", 4),
                                      ("medium", 5), ("large", 7), ("extra large", 8), ("xl", 8), ("giant", 9), ("family", 10), ("pitcher", 11)]
        var best: Int? = nil, bestLength = 0
        for (w, r) in words where w.count > bestLength && l.range(of: "\\b\(w)\\b", options: .regularExpression) != nil { best = r; bestLength = w.count }
        if let best { return (best, 0) }
        if let m = l.range(of: "[0-9]+(\\.[0-9]+)?", options: .regularExpression), let n = Double(l[m]) { return (20, n) }
        if l.contains("cup") { return (2, 0) }
        if l.contains("bowl") { return (6, 0) }
        return (30, 0)
    }
}

/// A menu item with its size variants ("French Fries": Small, Medium, Large). One size with an empty label means the item has no sizes.
public struct MenuItem: Sendable, Equatable, Identifiable {
    public struct Size: Sendable, Equatable, Identifiable { public var label: String; public var key: String; public var id: String { key } }
    public var name: String
    public var sizes: [Size]
    public var id: String { name }
}

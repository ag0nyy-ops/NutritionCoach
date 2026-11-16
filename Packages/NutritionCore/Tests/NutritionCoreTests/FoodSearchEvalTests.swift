import XCTest
@testable import NutritionCore

/// The index the app ships (`App/Resources/foods.sqlite`), opened read-only under an empty in-memory cache, as in the app. Loaded once for every search test.
enum SearchFixture {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let dataFile = repo.appending(path: "tools/data/foods.bin")
    static let shipped = repo.appending(path: "App/Resources/foods.sqlite")
    static let index: LocalFoodIndex = try! LocalFoodIndex(base: LocalFoodIndex(readOnly: shipped.path))
    static let rows: [FoodRow] = index.allRows()
}

struct GoldenQuery {
    var query: String
    var type: String
    var accepted: [(kinds: Set<Character>, name: NSRegularExpression, brand: NSRegularExpression?)]

    static let all: [GoldenQuery] = {
        let url = Bundle.module.url(forResource: "golden", withExtension: "tsv", subdirectory: "Golden")!
        return try! String(contentsOf: url, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            let accepted = f[2].components(separatedBy: " ;; ").map { alt -> (Set<Character>, NSRegularExpression, NSRegularExpression?) in
                let kinds = alt.prefix { $0 != ":" }
                let rest = alt.dropFirst(kinds.count + 1).components(separatedBy: "@")
                return (Set(kinds), try! NSRegularExpression(pattern: rest[0], options: .caseInsensitive),
                        rest.count > 1 ? try! NSRegularExpression(pattern: rest[1], options: .caseInsensitive) : nil)
            }
            return GoldenQuery(query: f[0], type: f[1], accepted: accepted)
        }
    }()

    static func letter(_ k: FoodKind) -> Character { k.isGeneric ? "g" : k == .restaurant ? "r" : "p" }
    func accepts(kind: FoodKind, name: String, brand: String) -> Bool {
        accepted.contains { a in
            a.kinds.contains(Self.letter(kind)) && a.name.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
                && (a.brand.map { $0.firstMatch(in: brand, range: NSRange(brand.startIndex..., in: brand)) != nil } ?? true)
        }
    }

    /// 70% to tune on, 30% held out, split evenly inside each query type (every 10 queries: 7 train, 3 test).
    static let split: (train: [GoldenQuery], test: [GoldenQuery]) = {
        var train: [GoldenQuery] = [], test: [GoldenQuery] = []
        for type in Set(all.map(\.type)).sorted() {
            for (i, q) in all.filter({ $0.type == type }).enumerated() { if [2, 5, 8].contains(i % 10) { test.append(q) } else { train.append(q) } }
        }
        return (train, test)
    }()
}

struct Metrics: CustomStringConvertible {
    var n = 0, top1 = 0, top3 = 0, rr = 0.0
    mutating func add(rank: Int?) { n += 1; if let r = rank { if r == 0 { top1 += 1 }; if r < 3 { top3 += 1 }; rr += 1 / Double(r + 1) } }
    var t1: Double { Double(top1) / Double(max(n, 1)) }
    var t3: Double { Double(top3) / Double(max(n, 1)) }
    var mrr: Double { rr / Double(max(n, 1)) }
    var description: String { String(format: "n=%d top-1 %.1f%% top-3 %.1f%% MRR %.3f", n, t1 * 100, t3 * 100, mrr) }
}

enum Eval {
    /// The new engine: position of the first accepted result in the top 10.
    static func rank(_ g: GoldenQuery, engine: FoodSearchEngine) -> Int? {
        engine.local(g.query).ranked.prefix(10).firstIndex { g.accepts(kind: $0.row.kind, name: $0.row.name, brand: $0.row.brand) }
    }
    static func run(_ queries: [GoldenQuery], engine: FoodSearchEngine) -> Metrics {
        var m = Metrics()
        for g in queries { m.add(rank: rank(g, engine: engine)) }
        return m
    }

    /// The search before this work (`FoodSearch.merge`: every word must start a word of the name or brand; exact > prefix > contains; a small source bonus),
    /// given the same foods. The raw text is searched as typed, so an amount in front ("2 eggs") or a typo finds nothing, exactly as it did.
    static let baselinePool: [(c: FoodCandidate, kind: FoodKind, text: String)] = SearchFixture.rows.map { r in
        (FoodCandidate(name: r.name, brand: r.brand, externalID: r.key, source: .usda, per100g: Nutrition(kcal: r.kcal, protein: r.protein, carbs: r.carbs, fat: r.fat)),
         r.kind, (r.name + " " + r.brand).lowercased())
    }
    nonisolated(unsafe) static var baselineMemo: [String: Int?] = [:]
    static func baselineRank(_ g: GoldenQuery) -> Int? {
        if let hit = baselineMemo[g.query] { return hit }
        let r = computeBaselineRank(g); baselineMemo[g.query] = .some(r)
        return r
    }
    static func computeBaselineRank(_ g: GoldenQuery) -> Int? {
        let words = FoodText.words(g.query)
        guard let first = words.first else { return nil }
        let pool = baselinePool.filter { $0.text.contains(first.prefix(3)) }                    // cheap prefilter; `merge` does the real matching
        let kinds = Dictionary(pool.map { ($0.c.externalID!, $0.kind) }, uniquingKeysWith: { a, _ in a })
        let ranked = FoodSearch.merge(local: [], remote: pool.map(\.c), query: g.query)
        return ranked.prefix(10).firstIndex { g.accepts(kind: kinds[$0.externalID!] ?? .branded, name: $0.name, brand: $0.brand) }
    }
    static func baseline(_ queries: [GoldenQuery]) -> Metrics {
        var m = Metrics()
        for g in queries { m.add(rank: baselineRank(g)) }
        return m
    }
}

final class FoodSearchEvalTests: XCTestCase {
    func test_goldenSetIsBigEnoughAndEveryQueryHasAnAnswerInTheCorpus() {
        XCTAssertGreaterThanOrEqual(GoldenQuery.all.count, 150)
        for type in ["generic", "branded", "restaurant", "typo", "quantity"] { XCTAssertGreaterThanOrEqual(GoldenQuery.all.filter { $0.type == type }.count, 20, type) }
        for g in GoldenQuery.all {
            XCTAssertTrue(SearchFixture.rows.contains { g.accepts(kind: $0.kind, name: $0.name, brand: $0.brand) }, "no food in the corpus is accepted for “\(g.query)”")
        }
        XCTAssertEqual(GoldenQuery.split.train.count + GoldenQuery.split.test.count, GoldenQuery.all.count)
    }

    /// Prints the before/after table (EVAL lines) and holds the tuned engine to its measured level.
    func test_goldenSetMetrics() {
        let engine = FoodSearchEngine(index: SearchFixture.index, weights: .tuned)
        let (train, test) = GoldenQuery.split
        let before = Eval.baseline(GoldenQuery.all), after = Eval.run(GoldenQuery.all, engine: engine)
        print("EVAL before (all)   \(before)")
        print("EVAL after  (all)   \(after)")
        print("EVAL after  (train) \(Eval.run(train, engine: engine))")
        print("EVAL after  (test)  \(Eval.run(test, engine: engine))")
        print("EVAL before (test)  \(Eval.baseline(test))")
        print("EVAL untuned (all)  \(Eval.run(GoldenQuery.all, engine: FoodSearchEngine(index: SearchFixture.index, weights: .untuned)))")
        for type in ["generic", "branded", "restaurant", "typo", "quantity"] {
            let qs = GoldenQuery.all.filter { $0.type == type }
            print("EVAL \(type): before \(Eval.baseline(qs)) | after \(Eval.run(qs, engine: engine))")
        }
        if ProcessInfo.processInfo.environment["EVAL_MISSES"] != nil {
            for g in GoldenQuery.all where (Eval.rank(g, engine: engine) ?? 9) >= 3 {
                let r = engine.local(g.query)
                print("MISS [\(g.query)] rank \(Eval.rank(g, engine: engine).map(String.init) ?? "-") tokens \(r.query.tokens) corr \(r.query.corrections)")
                for h in r.ranked.prefix(4) { print("MISS      \(String(format: "%.2f", h.score)) \(h.row.kind) \(h.row.brand) | \(h.row.name)") }
            }
        }
        XCTAssertGreaterThan(after.t3, before.t3)
        XCTAssertGreaterThan(after.mrr, before.mrr)
        // the target: top-3 of at least 90%, on the whole set and on the held-out 30% the weights never saw
        XCTAssertGreaterThanOrEqual(after.t3, 0.90)
        XCTAssertGreaterThanOrEqual(Eval.run(test, engine: engine).t3, 0.90)
    }

    /// `TUNE=1 swift test --filter test_tuneWeights`: coordinate ascent on the 70% split, then the held-out 30%. Prints the weights to paste into `RankWeights.tuned`.
    func test_tuneWeights() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TUNE"] != nil, "set TUNE=1 to run the tuner")
        let (train, test) = GoldenQuery.split
        // neither the candidates nor their features depend on the weights: compute them once, then a trial is only dot products and a sort.
        // (The duplicate collapse is skipped here; the final numbers below come from the real engine.)
        let base = FoodSearchEngine(index: SearchFixture.index, weights: .untuned)
        let pool: [[(f: [Double], ok: Bool, key: String)]] = train.map { g in
            let q = base.parse(g.query)
            return base.candidates(q).map { h in (FoodRanker.features(h.row, query: q), g.accepts(kind: h.row.kind, name: h.row.name, brand: h.row.brand), h.row.key) }
        }
        func objective(_ w: RankWeights, _ qs: [GoldenQuery]) -> Double {
            var m = Metrics()
            for hits in pool {
                let ranked = hits.map { (FoodRanker.score($0.f, w), $0.key, $0.ok) }.sorted { ($0.0, $1.1) > ($1.0, $0.1) }
                m.add(rank: ranked.prefix(10).firstIndex { $0.2 })
            }
            return m.mrr + m.t3 + 0.5 * m.t1
        }
        var w = RankWeights.untuned, best = objective(w, train)
        print("TUNE start \(best)")
        for round in 0..<4 {
            var improved = false
            for i in 0..<RankWeights.tunable {
                for factor in [0.0, 0.25, 0.5, 0.75, 0.9, 1.1, 1.25, 1.5, 2, 3, 4] {
                    var trial = w; trial[i] = max(0, w[i] * factor + (w[i] == 0 && factor > 1 ? 0.5 : 0))
                    let o = objective(trial, train)
                    if o > best + 1e-9 { best = o; w = trial; improved = true }
                }
            }
            print("TUNE round \(round) objective \(best) weights \(RankWeights.names.indices.map { "\(RankWeights.names[$0]) = \(w[$0])" }.joined(separator: ", "))")
            if !improved { break }
        }
        let e = FoodSearchEngine(index: SearchFixture.index, weights: w)
        print("TUNE train \(Eval.run(train, engine: e))")
        print("TUNE test  \(Eval.run(test, engine: e))")
    }
}

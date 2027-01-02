import XCTest
@testable import NutritionCore

/// A network source for tests: answers with fixed foods, fails like an offline request, or waits (to be cancelled).
private struct StubSource: FoodSearchSource {
    enum Mode { case foods([FoodCandidate]), offline, slow(Flag) }
    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var s = false, v = false
        var started: Bool { get { lock.withLock { s } } set { lock.withLock { s = newValue } } }
        var cancelled: Bool { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
    }
    let id: FoodSourceID
    let isRemote = true
    let mode: Mode
    func search(_ q: ParsedQuery, limit: Int) async throws -> [SearchHit] {
        switch mode {
        case .foods(let f): return f.map { SearchHit(row: FoodRow(key: $0.id, kind: $0.resolvedKind, name: $0.name, brand: $0.brand), score: 0, group: .packaged, candidate: $0) }
        case .offline: throw URLError(.notConnectedToInternet)
        case .slow(let flag):
            flag.started = true
            do { try await Task.sleep(for: .seconds(30)) } catch { flag.cancelled = true; throw error }
            return []
        }
    }
}

final class FoodSearchEngineTests: XCTestCase {
    private var engine: FoodSearchEngine { FoodSearchEngine(index: SearchFixture.index) }
    private func food(_ name: String, brand: String = "", kcal: Double = 100, p: Double = 10, c: Double = 10, f: Double = 2.2, source: FoodSource = .usda, id: String? = nil, barcode: String? = nil) -> FoodCandidate {
        FoodCandidate(name: name, brand: brand, barcode: barcode, externalID: id ?? name, source: source, per100g: Nutrition(kcal: kcal, protein: p, carbs: c, fat: f))
    }

    // MARK: normalisation and intent

    func test_normalisation() {
        for (a, b) in [("McDonald's", "mcdonalds"), ("McDonald’s", "mcdonalds"), ("Jalapeño Poppers", "jalapeno poppers"), ("7UP", "7 up"), ("seven up", "7 up"),
                       ("Mac & Cheese", "mac and cheese"), ("Chick-fil-A", "chick fil a"), ("2% Milk", "2 % milk"), ("  Häagen-Dazs  ", "haagen dazs"), ("M&M's", "m and ms")] {
            XCTAssertEqual(FoodText.normalize(a), b, a)
        }
        // light stemming on both sides: plurals meet
        XCTAssertEqual(FoodText.words(FoodText.normalize("Strawberries")), FoodText.words(FoodText.normalize("strawberry")))
        XCTAssertEqual(FoodText.words(FoodText.normalize("mcdonald's")), FoodText.words(FoodText.normalize("McDonalds")))
        // ASCII names take a faster path than names with accents or curly quotes: both must spell things the same way
        for a in ["Ben & Jerry's 2%", "7UP 12fl.oz (4pk)", "  eight-piece   McNuggets ", "one&two%three", "x2y", ""] {
            XCTAssertEqual(FoodText.normalize(a + " é"), FoodText.normalize(a + " e"), a)
        }
    }

    func test_intentDetection() {
        let e = engine
        XCTAssertEqual(e.parse("mcdonalds big mac").intent, .restaurant(chain: "McDonald's"))
        XCTAssertEqual(e.parse("McDonald's big mac").tokens, ["big", "mac"])
        XCTAssertEqual(e.parse("big mac mcd").intent, .restaurant(chain: "McDonald's"))                  // alias, anywhere in the text
        XCTAssertEqual(e.parse("bk whopper").intent, .restaurant(chain: "Burger King"))
        XCTAssertEqual(e.parse("chicken breast").intent, .food)
        XCTAssertEqual(e.parse("0643843714477").intent, .barcode("0643843714477"))
        XCTAssertEqual(e.parse("0 64384 37144 77").intent, .barcode("0643843714477"))
        let q = e.parse("2 eggs")
        XCTAssertEqual(q.quantity?.quantity, 2); XCTAssertEqual(q.tokens, ["egg"])
        XCTAssertEqual(e.parse("coke").tokens, ["coca", "cola"])                                         // alias map
        XCTAssertNil(e.parse("quarter pounder").quantity)
        XCTAssertEqual(e.parse("quarter pounder").tokens, ["quarter", "pounder"])
    }

    func test_damerauLevenshtein() {
        XCTAssertEqual(Fuzzy.distance("chiken", "chicken"), 1); XCTAssertEqual(Fuzzy.distance("brest", "breast"), 1)
        XCTAssertEqual(Fuzzy.distance("avacado", "avocado"), 1); XCTAssertEqual(Fuzzy.distance("recieve", "receive"), 1)   // a swap is one edit
        XCTAssertEqual(Fuzzy.distance("strawbery", "strawberry"), 1); XCTAssertEqual(Fuzzy.distance("egg", "egg"), 0)
        XCTAssertGreaterThan(Fuzzy.distance("rice", "beef"), 2)
        let e = engine
        XCTAssertEqual(e.parse("chiken brest").corrections[0]?.first, "chicken")
        XCTAssertEqual(e.parse("chiken brest").corrections[1]?.first, "breast")
        XCTAssertTrue(e.parse("chicken breast").corrections.isEmpty, "known words are left alone")
        XCTAssertTrue(e.parse("chick").corrections.isEmpty, "a word still being typed is not a typo")
    }

    // MARK: ranking

    func test_featurePenaltiesAndTrust() {
        let q = QueryParser.parse("protein bar")
        func row(_ kind: FoodKind, kcal: Double, p: Double, c: Double, f: Double, name: String = "Protein Bar") -> FoodRow {
            var r = FoodRow(key: UUID().uuidString, kind: kind, name: name); r.kcal = kcal; r.protein = p; r.carbs = c; r.fat = f; r.servingKnown = true; return r
        }
        let names = RankWeights.names
        let good = FoodRanker.features(row(.branded, kcal: 380, p: 30, c: 40, f: 11), query: q)          // 4*30 + 4*40 + 9*11 = 379
        let offBy40 = FoodRanker.features(row(.branded, kcal: 380, p: 30, c: 40, f: 40), query: q)       // 640 calculated vs 380 listed
        XCTAssertEqual(good[names.firstIndex(of: "atwater")!], 0)
        XCTAssertGreaterThan(offBy40[names.firstIndex(of: "atwater")!], 0.5)
        XCTAssertEqual(FoodRanker.features(row(.branded, kcal: 400, p: 30, c: 40, f: 11), query: q)[names.firstIndex(of: "atwater")!], 0, "within 15% is not penalised")
        let junk = FoodRanker.features(row(.branded, kcal: 0, p: 30, c: 40, f: 11, name: "PROTEIN BAR 12/1.59 OZ CASE"), query: q)
        XCTAssertGreaterThan(junk[names.firstIndex(of: "junk")!], 0.5)
        let w = RankWeights.tuned
        XCTAssertGreaterThan(FoodRanker.score(good, w), FoodRanker.score(offBy40, w))
        XCTAssertGreaterThan(FoodRanker.score(good, w), FoodRanker.score(junk, w))
        // source trust: Foundation / SR Legacy > FNDDS > chain menus > branded > Open Food Facts
        let t = FoodRanker.trust
        XCTAssertTrue(t[.foundation]! >= t[.srLegacy]! && t[.srLegacy]! > t[.fndds]! && t[.fndds]! > t[.branded]! && t[.branded]! > t[.openFoodFacts]!)
    }

    func test_whatYouEatRanksFirstAndRecencyDecays() {
        let now = Date()
        var mine = food("Kirkland Greek Yogurt Nonfat", brand: "Kirkland Signature", kcal: 59, p: 10, c: 3.6, f: 0.4, id: "mine")
        mine.localID = UUID(); mine.useCount = 12; mine.lastUsed = now.addingTimeInterval(-86_400)
        let r = engine.local("greek yogurt", library: [mine], now: now)
        XCTAssertEqual(r.ranked.first?.candidate?.localID, mine.localID)
        XCTAssertEqual(r.groups.first?.group, .yours)
        // the same food last eaten a year ago no longer outranks the staple entry
        mine.lastUsed = now.addingTimeInterval(-365 * 86_400); mine.useCount = 1
        let old = engine.local("greek yogurt", library: [mine], now: now)
        XCTAssertNotEqual(old.ranked.first?.candidate?.localID, mine.localID)
        let i = RankWeights.names.firstIndex(of: "personal")!
        var row = LibrarySource.row(mine); row.useCount = 12; row.lastUsed = now
        let fresh = FoodRanker.features(row, query: r.query, now: now)[i]
        row.lastUsed = now.addingTimeInterval(-60 * 86_400)
        XCTAssertGreaterThan(fresh, FoodRanker.features(row, query: r.query, now: now)[i])
    }

    func test_duplicatesAcrossSourcesCollapse() {
        let e = engine
        let q = e.parse("zzyx protein crisps")
        func hit(_ id: String, kcal: Double, source: FoodSource) -> SearchHit {
            let c = food("Zzyx Protein Crisps", brand: "Zzyx", kcal: kcal, p: 40, c: 30, f: 12, source: source, id: id)
            var row = LibrarySource.row(c); row.key = id
            return SearchHit(row: row, score: 0, group: .packaged, candidate: c)
        }
        // same name and brand, calories within 3%: one result (the more trusted source). 12% apart: a different product.
        let ranked = e.rank([hit("off", kcal: 392, source: .off), hit("usda", kcal: 388, source: .usda), hit("other", kcal: 440, source: .off)], query: q)
        XCTAssertEqual(ranked.map(\.row.key), ["usda", "other"])
    }

    func test_groupsAndOrder() {
        let e = engine
        XCTAssertEqual(e.local("mcdonalds cheeseburger").groups.first?.group, .restaurants, "a brand-led query leads with that chain")
        XCTAssertEqual(e.local("mcdonalds cheeseburger").ranked.first?.row.brand, "McDonald's")
        XCTAssertEqual(e.local("banana").groups.first?.group, .foods)
        XCTAssertTrue(e.local("cheerios").groups.contains { $0.group == .packaged })
        XCTAssertTrue(e.local("mcdonalds").ranked.isEmpty, "just a chain's name: its menu is browsed, not searched")
    }

    func test_indexFoodsCarryServingsFromTheSource() throws {
        let e = engine
        let egg = try XCTUnwrap(e.local("egg whole raw").ranked.first.flatMap(e.food(for:)))
        XCTAssertFalse(egg.serving.isPer100g, "\(egg.name): \(egg.servingLabel)")
        let bigMac = try XCTUnwrap(e.local("mcdonalds big mac").ranked.first.flatMap(e.food(for:)))
        XCTAssertEqual(bigMac.brand, "McDonald's"); XCTAssertEqual(bigMac.servingGrams, 219, accuracy: 1)
        let cheerios = try XCTUnwrap(e.local("cheerios").ranked.first { $0.group == .packaged }.flatMap(e.food(for:)))
        XCTAssertFalse(cheerios.serving.isPer100g); XCTAssertNotNil(cheerios.barcode)
        // and a quantity typed in front applies to it
        let two = e.local("2 eggs")
        let first = try XCTUnwrap(two.ranked.first.flatMap(e.food(for:)))
        XCTAssertNotNil(two.query.quantity.flatMap { ServingResolver.apply($0, to: first.resolvedServing) })
    }

    func test_localSearchIsFast() {
        let e = engine
        _ = e.local("warm up")
        var times: [Double] = []
        for g in GoldenQuery.all { let t = Date(); _ = e.local(g.query); times.append(Date().timeIntervalSince(t) * 1000) }
        times.sort()
        let median = times[times.count / 2], p95 = times[Int(Double(times.count) * 0.95)]
        print("EVAL local search latency: median \(String(format: "%.1f", median)) ms, p95 \(String(format: "%.1f", p95)) ms over \(times.count) queries (debug build, \(SearchFixture.rows.count) foods)")
        XCTAssertLessThan(median, 50)
    }

    // MARK: network merge, cache, offline

    func test_offlineKeepsLocalResultsAndSaysSo() async {
        var last: SearchResults?
        var states: [NetworkState] = []
        for await r in engine.results(for: "banana", library: [], remote: [StubSource(id: .usda, mode: .offline), StubSource(id: .openFoodFacts, mode: .offline)], debounce: .zero) {
            last = r; states.append(r.network)
        }
        XCTAssertEqual(states.first, .loading, "local results are delivered before the network answers")
        XCTAssertEqual(last?.network, .offline)
        XCTAssertFalse(last?.ranked.isEmpty ?? true)
    }

    func test_networkResultsAreMergedCachedAndFoundOfflineNextTime() async throws {
        let index = try LocalFoodIndex()
        let e = FoodSearchEngine(index: index)
        var bar = food("Glorp Bar Peanut Crunch", brand: "Glorp", kcal: 410, p: 30, c: 40, f: 14, source: .off, id: "0012345678905", barcode: "0012345678905")
        bar.servingGrams = 60; bar.servingLabel = "1 bar (60 g)"
        XCTAssertTrue(e.local("glorp bar").ranked.isEmpty)
        var last: SearchResults?
        for await r in e.results(for: "glorp bar", library: [], remote: [StubSource(id: .openFoodFacts, mode: .foods([bar])), StubSource(id: .usda, mode: .offline)], debounce: .zero) { last = r }
        XCTAssertEqual(last?.network, .online, "one source answering is online")
        XCTAssertEqual(last?.ranked.first?.row.name, "Glorp Bar Peanut Crunch")
        // offline next time: text search and barcode both find the cached copy, serving intact
        let again = e.local("glorp peanut")
        XCTAssertEqual(again.ranked.first.flatMap(e.food(for:))?.servingLabel, "1 bar (60 g)")
        XCTAssertEqual(e.local("0012345678905").barcodeHit?.name, "Glorp Bar Peanut Crunch")
        XCTAssertEqual(e.local("12345678905").barcodeHit?.name, "Glorp Bar Peanut Crunch", "leading zeros don't matter")
    }

    func test_aNetworkResultTheBundleKnowsIsShownWithItsPortions() async throws {
        let e = engine
        let bundled = try XCTUnwrap(e.local("egg whole raw fresh").ranked.first { $0.row.kind == .srLegacy })
        let id = String(bundled.row.key.dropFirst("usda:".count))
        let bare = food(bundled.row.name, kcal: bundled.row.kcal, id: id)                                 // as the USDA search API returns it: no portions
        XCTAssertTrue(bare.serving.isPer100g)
        let merged = e.merge(SearchResults(query: e.parse("egg")), remote: [bare])
        XCTAssertEqual(merged.ranked.first?.candidate?.serving.isPer100g, false)
    }

    func test_cancellingTheSearchCancelsTheNetworkWork() async throws {
        let flag = StubSource.Flag()
        let stream = engine.results(for: "banana", library: [], remote: [StubSource(id: .usda, mode: .slow(flag))], debounce: .zero)
        let task = Task { for await _ in stream {} }
        // cancel only once the request is in flight: a slow machine can take longer than any fixed sleep to finish the local search
        for _ in 0..<1000 where !flag.started { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(flag.started, "the network request never began")
        task.cancel()
        _ = await task.value
        for _ in 0..<200 where !flag.cancelled { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(flag.cancelled, "a stale query's request is cancelled, not left running")
    }

    func test_shippedIndexIsCurrentReadOnlyAndKeepsItsAttribution() throws {
        XCTAssertGreaterThan(SearchFixture.index.count, 10_000)
        XCTAssertEqual(SearchFixture.index.bundleVersion, try BundledFoods.lines(SearchFixture.dataFile).header.version,
                       "App/Resources/foods.sqlite is older than tools/data/foods.bin: BUILD_INDEX=1 swift test --filter test_buildBundledIndex")
        XCTAssertTrue(SearchFixture.index.sources.contains { $0.name.contains("USDA") && $0.license.contains("Public domain") })
        XCTAssertFalse(SearchFixture.index.sources.contains { $0.name.contains("Open Food Facts") }, "foods.sqlite holds no Open Food Facts data: that is only in the separate grocery database, which carries its own attribution")
        XCTAssertEqual(SearchFixture.index.menuDataYear, 2026)   // the chains' own menus come first; MenuStat (2018) is kept for chains they do not cover
        // the shipped file is never written: caching into it directly changes nothing, and nothing appears beside it
        let shipped = try LocalFoodIndex(readOnly: SearchFixture.shipped.path)
        let before = shipped.count
        shipped.cache([food("Glorp Bar", brand: "Glorp", source: .off, id: "0012345678905")])
        XCTAssertEqual(shipped.count, before)
        for suffix in ["-wal", "-shm", "-journal"] { XCTAssertFalse(FileManager.default.fileExists(atPath: SearchFixture.shipped.path + suffix)) }
    }

    func test_cacheLayersOverTheShippedIndex() throws {
        let index = try LocalFoodIndex(base: LocalFoodIndex(readOnly: SearchFixture.shipped.path))
        let e = FoodSearchEngine(index: index)
        let before = index.count
        var bar = food("Glorp Bar Peanut Crunch", brand: "Glorp", kcal: 410, p: 30, c: 40, f: 14, source: .off, id: "0012345678905", barcode: "0012345678905")
        bar.servingGrams = 60; bar.servingLabel = "1 bar (60 g)"
        let egg = try XCTUnwrap(e.local("egg whole raw fresh").ranked.first { $0.row.kind == .srLegacy })
        index.cache([bar, food(egg.row.name, id: String(egg.row.key.dropFirst("usda:".count)))])
        XCTAssertEqual(index.count, before + 1, "the cached food is added; a food the shipped index has is not duplicated")
        XCTAssertEqual(e.local("glorp peanut").ranked.first.flatMap(e.food(for:))?.servingLabel, "1 bar (60 g)")
        XCTAssertEqual(e.local("0012345678905").barcodeHit?.name, "Glorp Bar Peanut Crunch")
        XCTAssertEqual(index.cachedFoods().map(\.name), ["Glorp Bar Peanut Crunch"])
        XCTAssertEqual(e.local("egg whole raw fresh").ranked.first?.row.key, FoodSearchEngine(index: SearchFixture.index).local("egg whole raw fresh").ranked.first?.row.key)
        XCTAssertFalse(index.chains.isEmpty); XCTAssertNotNil(index.vocab["glorp"]); XCTAssertNotNil(index.vocab["chicken"])
    }

    // MARK: fixes from the 2026-11-16 review

    func test_typoInAMultiWordQueryStillMatchesEveryWord() {
        let e = engine
        let q = e.parse("grek yogurt")
        XCTAssertEqual(q.corrections[0]?.first, "greek")
        // the corrected query is valid FTS5 (it was a syntax error, hidden by the partial-match fallback): hundreds of full matches, not 60 partial ones
        XCTAssertGreaterThan(SearchFixture.index.candidates(match: IndexSource.match(q), kinds: [.branded], limit: 150).count, 100)
        XCTAssertTrue(e.local("chiken breast").ranked.prefix(10).allSatisfy { $0.row.name.localizedCaseInsensitiveContains("chicken") })
    }

    func test_fullMatchesAreNotPaddedWithPartialOnes() {
        let names = engine.local("big mac").ranked.map { $0.row.name + " | " + $0.row.brand }          // a word may match in the brand ("Big Boy" macaroni)
        XCTAssertFalse(names.isEmpty)
        XCTAssertTrue(names.allSatisfy { $0.localizedCaseInsensitiveContains("mac") && $0.localizedCaseInsensitiveContains("big") }, "\(names.prefix(12))")
    }

    func test_defaultServingsFromTheReview() throws {
        let e = engine
        // USDA's own default portion wins over a smaller named item on the same food
        let bigMac = try XCTUnwrap(e.index?.food(key: "usda:2706916"))
        XCTAssertEqual(bigMac.servingGrams, 205, accuracy: 1, bigMac.servingLabel)
        let egg = try XCTUnwrap(e.local("2 eggs").ranked.first.flatMap(e.food(for:)))
        XCTAssertEqual(egg.servingLabel, "1 egg (50 g)")
        // a label serving entered as "MG" with a gram-sized number is grams; real milligram amounts still convert
        XCTAssertEqual(ServingResolver.resolve(.usdaBranded(servingSize: 68, servingSizeUnit: "MG", householdServingFullText: "1 BAR")).serving.grams, 68)
        XCTAssertEqual(ServingResolver.resolve(.usdaBranded(servingSize: 28000, servingSizeUnit: "MG", householdServingFullText: nil)).serving.grams, 28)
        XCTAssertEqual(HouseholdMeasure.parse("1 box")?.unit, "box")
        // a menu item with no weight: a count is that many items, a typed weight is one item, never a multiple of the nominal 100 g
        let menu = try XCTUnwrap(e.index?.food(key: "menustat:ms180"))
        XCTAssertTrue(menu.isWeightless)
        XCTAssertEqual(DescribeResolver.grams(for: ParsedFoodItem(query: "big mac", quantity: 2), matched: menu).grams, 200)
        XCTAssertEqual(DescribeResolver.grams(for: ParsedFoodItem(query: "big mac", quantity: 215, unit: .gram), matched: menu).grams, 100)
        // a large per-item menu food is not ranked as junk
        let i = RankWeights.names.firstIndex(of: "junk")!
        var row = FoodRow(key: "x", kind: .restaurant, name: "Double Quarter Pounder w/ Cheese", brand: "McDonald's"); row.kcal = 770; row.protein = 48; row.carbs = 43; row.fat = 45
        XCTAssertEqual(FoodRanker.features(row, query: e.parse("quarter pounder"))[i], 0)
    }

    func test_noGarbledNamesAndApostropheSIsKept() {
        XCTAssertFalse(SearchFixture.rows.contains { $0.name.contains("\u{FFFD}") || $0.brand.contains("\u{FFFD}") || $0.category.contains("\u{FFFD}") }, "the 31° Below names were repaired")
        XCTAssertTrue(SearchFixture.rows.contains { $0.name == "Oreo 31° Below, Small" })
        let mac = ServingResolver.resolve(ServingFacts(portions: [FoodPortionInfo(amount: nil, unit: nil, modifier: nil, text: "1 MCDonald's Mac Jr", gramWeight: 135, rank: 1)]))
        XCTAssertTrue(mac.serving.label.localizedCaseInsensitiveContains("mcdonald's mac jr"), mac.serving.label)
    }

    func test_labelThousandsComma() {
        let l = LabelParser.parse(lines: ["Nutrition Facts", "Serving size 1 meal (400g)", "Calories 1,010", "Total Fat 40g", "Sodium 1,200mg", "Total Carbohydrate 10,5g", "Protein 30g"])
        XCTAssertEqual(l.kcal, 1010); XCTAssertEqual(l.sodiumMg, 1200); XCTAssertEqual(l.carbs, 10.5)
    }

    func test_cachedFoodsSurviveACrowdedQuery() throws {
        let index = try LocalFoodIndex(base: LocalFoodIndex(readOnly: SearchFixture.shipped.path))
        index.cache([food("Glorp Greek Yogurt Vanilla", brand: "Glorp", kcal: 90, source: .off, id: "0012345678912", barcode: "0012345678912")])
        let rows = index.candidates(match: "\"greek\"* AND \"yogurt\"*", kinds: [.branded, .openFoodFacts], limit: 150)
        XCTAssertTrue(rows.contains { $0.brand == "Glorp" }, "a food found online is still found offline when the bundle has 150 better-scored matches")
    }

    func test_aCachedFoodKeepsItsServingWhenRefetchedWithoutOne() throws {
        let index = try LocalFoodIndex()
        var bar = food("Glorp Bar", brand: "Glorp", source: .off, id: "0012345678905", barcode: "0012345678905")
        bar.servingGrams = 60; bar.servingLabel = "1 bar (60 g)"
        index.cache([bar])
        index.cache([food("Glorp Bar", brand: "Glorp", source: .off, id: "0012345678905", barcode: "0012345678905")])      // the fallback search: no serving
        XCTAssertEqual(index.food(barcode: "0012345678905")?.servingLabel, "1 bar (60 g)")
        bar.servingLabel = "1 bar (62 g)"; bar.servingGrams = 62
        index.cache([bar])
        XCTAssertEqual(index.food(barcode: "0012345678905")?.servingLabel, "1 bar (62 g)", "a copy with a serving still replaces it")
    }

    /// Makes the index the app ships from the data file. Run after `tools/data/build_foods.py`:
    /// `BUILD_INDEX=1 swift test --filter test_buildBundledIndex`
    func test_buildBundledIndex() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BUILD_INDEX"] == "1", "set BUILD_INDEX=1 to rebuild App/Resources/foods.sqlite")
        let out = SearchFixture.shipped
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: out.path + suffix) }
        let started = Date()
        do {
            let index = try LocalFoodIndex(path: out.path)
            let n = try index.loadBundle(from: SearchFixture.dataFile)
            try index.compact()
            print("BUILD indexed \(n) foods in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        }
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: out.path + suffix) }       // SQLite can leave an empty -shm behind after leaving WAL mode
        let size = (try FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
        print("BUILD \(out.path): \(size / 1_000_000) MB")
        XCTAssertGreaterThan(try LocalFoodIndex(readOnly: out.path).count, 10_000)
    }
}

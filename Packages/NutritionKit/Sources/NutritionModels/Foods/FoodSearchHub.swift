import Foundation
import os
import NutritionCore

/// USDA FoodData Central over the network. A barcode query looks the product up; anything else is a text search.
public struct USDASource: FoodSearchSource {
    public let id = FoodSourceID.usda
    public let isRemote = true
    let key: String
    public init(key: String) { self.key = key }
    public func search(_ q: ParsedQuery, limit: Int) async throws -> [SearchHit] {
        if case .barcode = q.intent { return [] }                                    // barcodes go through `FoodSearchHub.lookup`
        return try await FoodSearchService.shared.usda(q.remoteText, key: key).map { SearchHit($0) }
    }
}

/// Open Food Facts over the network, for products the grocery database doesn't have. Results are cached per user on this device.
public struct OpenFoodFactsSource: FoodSearchSource {
    public let id = FoodSourceID.openFoodFacts
    public let isRemote = true
    public init() {}
    public func search(_ q: ParsedQuery, limit: Int) async throws -> [SearchHit] {
        if case .barcode(let code) = q.intent {
            return try await FoodSearchService.shared.find(barcode: code, usdaKey: SharedStore.usdaKey).map { [SearchHit($0)] } ?? []
        }
        return try await FoodSearchService.shared.openFoodFacts(q.remoteText).map { SearchHit($0) }
    }
}

extension ParsedQuery {
    /// What to send to a network source: the corrected words, with the chain's name back in front for a brand-led query.
    var remoteText: String {
        var w = words.enumerated().map { corrections[$0.offset]?.first ?? $0.element }
        if case .restaurant(let chain) = intent { w.insert(chain, at: 0) }
        return w.joined(separator: " ")
    }
}
/// The app's one search engine: the prebuilt index in the app bundle (read-only), a small writable index for what the network returned, and the network sources.
public final class FoodSearchHub: Sendable {
    public static let shared = FoodSearchHub()
    private let engineTask: Task<FoodSearchEngine, Never>
    /// The opened index, once it is open, for the few places that need one answer without waiting (a food's other servings).
    private let opened = OSAllocatedUnfairLock<LocalFoodIndex?>(initialState: nil)

    /// Opens the index files off the main thread. Nothing is built at launch: the bundled foods arrive already indexed (`foods.sqlite`
    /// in the app, made by `test_buildBundledIndex`), so the first search has the whole index. `folder` nil = Application Support.
    /// The grocery database (`grocery.sqlite`, every packaged product with a barcode, built by tools/fooddb) is optional: from the app
    /// bundle when the build included it, else from `folder` when it was downloaded there. It sits over the bundled foods and replaces
    /// their few hundred brands; without it the app works as before.
    public init(bundled: URL? = Bundle.main.url(forResource: "foods", withExtension: "sqlite"),
                grocery: URL? = Bundle.main.url(forResource: "grocery", withExtension: "sqlite"), folder: URL? = nil) {
        let opened = self.opened
        engineTask = Task.detached(priority: .userInitiated) {
            let started = Date()
            let folder = folder ?? URL.applicationSupportDirectory
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let bundledIndex = bundled.flatMap { try? LocalFoodIndex(readOnly: $0.path) }
            let downloaded = folder.appending(path: "grocery.sqlite")
            let groceryFile = grocery ?? (FileManager.default.fileExists(atPath: downloaded.path) ? downloaded : nil)
            let groceryIndex = groceryFile.flatMap { try? LocalFoodIndex(readOnly: $0.path, base: bundledIndex, hiding: [.branded]) }
            let base = groceryIndex ?? bundledIndex
            let index = (try? LocalFoodIndex(path: folder.appending(path: "foodcache.sqlite").path, base: base)) ?? base
            // Older builds used one file that held the bundled foods (indexed at first launch, about 50 MB) and the cache. Keep its cached foods, drop the file.
            let old = folder.appending(path: "foodindex.sqlite")
            if FileManager.default.fileExists(atPath: old.path) {
                if let cached = (try? LocalFoodIndex(path: old.path))?.cachedFoods() { index?.cache(cached) }
                for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: old.path + suffix) }
            }
            let engine = FoodSearchEngine(index: index)
            opened.withLock { $0 = index }
            print("food index: \(index?.count ?? 0) foods ready in \(Int(Date().timeIntervalSince(started) * 1000)) ms\(bundledIndex == nil ? " (no prebuilt index in this bundle)" : "")\(groceryIndex == nil ? ", no grocery database" : ", grocery database \(groceryIndex?.groceryVersion ?? 0)"); USDA key: \(SharedStore.usdaKeySource)")
            return engine
        }
    }

    public var engine: FoodSearchEngine { get async { await engineTask.value } }

    /// The other household servings the index holds for a food that was saved to the library (the library keeps one serving per food, so
    /// "1 cup" and "1 Grand Mac" were gone once a food was logged). Looked up by the food's source id; empty when it is not in the index.
    public func alternateServings(for c: FoodCandidate) -> [Serving] {
        guard let id = c.externalID, !id.isEmpty, let index = opened.withLock({ $0 }) else { return [] }
        for key in ["\(c.source.rawValue):\(id)", "usda:\(id)", "menustat:\(id)", "off:\(id)"] {
            if let hit = index.food(key: key) { return hit.servings + [hit.serving] }
        }
        return []
    }
    /// Starts opening the index (call at launch so the first search doesn't wait for it).
    public func warmUp() { _ = engineTask }

    public static var remoteSources: [any FoodSearchSource] {
        [USDASource(key: SharedStore.usdaKey), OpenFoodFactsSource()]
    }

    /// Local results first, then an update per network source. `online: false` never touches the network.
    public func results(for text: String, library: [FoodCandidate], online: Bool = true) async -> AsyncStream<SearchResults> {
        await engine.results(for: text, library: library, remote: online ? Self.remoteSources : [])
    }

    /// The ranked foods for a query once every source has answered (the describe and photo flows want one final list).
    public func foods(for text: String, library: [FoodCandidate], online: Bool = true, limit: Int = 12) async -> [FoodCandidate] {
        let engine = await engine
        var last: SearchResults?
        for await r in engine.results(for: text, library: library, remote: online ? Self.remoteSources : [], debounce: .zero) { last = r }
        return (last?.ranked.prefix(limit) ?? []).compactMap(engine.food(for:))
    }

    /// A barcode: this device first (your library is checked by the caller; then the index), then Open Food Facts and USDA. A found product is cached.
    public func lookup(barcode: String, usdaKey: String, online: Bool = true) async -> FoodCandidate? {
        let engine = await engine
        if let hit = engine.index?.food(barcode: barcode) { return hit }
        guard online, let c = await FoodSearchService.shared.lookup(barcode: barcode, usdaKey: usdaKey) else { return nil }
        engine.index?.cache([c])
        return c
    }
}

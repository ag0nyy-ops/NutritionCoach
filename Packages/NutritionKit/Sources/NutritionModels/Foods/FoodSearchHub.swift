import Foundation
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

/// Open Food Facts over the network. Results are cached per user on this device, never bundled (ODbL).
public struct OpenFoodFactsSource: FoodSearchSource {
    public let id = FoodSourceID.openFoodFacts
    public let isRemote = true
    public init() {}
    public func search(_ q: ParsedQuery, limit: Int) async throws -> [SearchHit] {
        if case .barcode(let code) = q.intent {
            return await FoodSearchService.shared.lookup(barcode: code, usdaKey: SharedStore.defaults.string(forKey: SettingsKey.usdaKey) ?? "").map { [SearchHit($0)] } ?? []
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
/// The app's one search engine: the on-device index (bundled USDA foods + everything fetched before) and the network sources.
public final class FoodSearchHub: Sendable {
    public static let shared = FoodSearchHub()
    private let engineTask: Task<FoodSearchEngine, Never>

    /// `path` nil keeps the index in Application Support. Opening it (and loading the bundled foods the first time) happens off the main thread.
    public init(path: String? = nil, inMemory: Bool = false) {
        engineTask = Task.detached(priority: .userInitiated) {
            let file = path ?? URL.applicationSupportDirectory.appending(path: "foodindex.sqlite").path
            try? FileManager.default.createDirectory(at: URL(fileURLWithPath: file).deletingLastPathComponent(), withIntermediateDirectories: true)
            let index = try? LocalFoodIndex(path: inMemory ? nil : file)
            _ = try? index?.loadBundleIfNeeded()
            return FoodSearchEngine(index: index)
        }
    }

    public var engine: FoodSearchEngine { get async { await engineTask.value } }
    /// Starts opening the index (call at launch so the first search doesn't wait for it).
    public func warmUp() { _ = engineTask }

    public static var remoteSources: [any FoodSearchSource] {
        [USDASource(key: SharedStore.defaults.string(forKey: SettingsKey.usdaKey) ?? ""), OpenFoodFactsSource()]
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

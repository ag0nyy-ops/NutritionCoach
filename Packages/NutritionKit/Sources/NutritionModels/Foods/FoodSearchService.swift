import Foundation
import NutritionCore

/// The network side of food search: Open Food Facts and USDA FoodData Central. Free, keyless OFF; USDA uses the key from Settings
/// (DEMO_KEY, which is rate-limited, when none is set). Ranking and merging live in `FoodSearchEngine`.
public actor FoodSearchService {
    public static let shared = FoodSearchService()

    private let session: URLSession
    private var cache: [String: (at: Date, result: [FoodCandidate])] = [:]
    private let ttl: TimeInterval = 600

    public init(session: URLSession? = nil) {
        if let session { self.session = session } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 10
            cfg.httpAdditionalHeaders = ["User-Agent": "NutritionCoach-personal/1.0"]
            cfg.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 50 << 20)
            self.session = URLSession(configuration: cfg)
        }
    }

    /// One source's results for a query; throws when the source can't be reached (offline, timed out, rate limited).
    public func usda(_ query: String, key: String) async throws -> [FoodCandidate] {
        try await cached("usda|" + query.lowercased() + "|" + (key.isEmpty ? "demo" : "key")) { try await self.get(Self.usdaSearchURL(query, key: key), parse: FoodAPI.parseUSDASearch) }
    }
    public func openFoodFacts(_ query: String) async throws -> [FoodCandidate] {
        try await cached("off|" + query.lowercased()) { try await self.get(Self.offSearchURL(query), parse: FoodAPI.parseOFFSearch) }
    }

    private func cached(_ key: String, _ load: () async throws -> [FoodCandidate]) async throws -> [FoodCandidate] {
        if let hit = cache[key], Date().timeIntervalSince(hit.at) < ttl { return hit.result }
        let result = try await load()
        cache[key] = (Date(), result)
        return result
    }

    private func get(_ url: URL?, parse: (Data) -> [FoodCandidate]) async throws -> [FoodCandidate] {
        guard let url else { return [] }
        let (data, resp) = try await session.data(from: url)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
        return parse(data)
    }

    /// Open Food Facts first, then USDA branded, as the spec describes.
    public func lookup(barcode: String, usdaKey: String) async -> FoodCandidate? {
        let code = barcode.trimmingCharacters(in: .whitespaces)
        if let url = Self.offProductURL(code),
           let data = try? await session.data(from: url).0, let c = FoodAPI.parseOFFProduct(data) { return c }
        let q = FoodAPI.parseUSDASearch((try? await session.data(from: Self.usdaBarcodeURL(code, key: usdaKey)).0) ?? Data())
        return q.first { ($0.barcode ?? "").drop(while: { $0 == "0" }) == code.drop(while: { $0 == "0" }) }
    }

    // MARK: URLs

    static func offSearchURL(_ q: String) -> URL? {
        var c = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")
        c?.queryItems = [.init(name: "search_terms", value: q), .init(name: "search_simple", value: "1"), .init(name: "action", value: "process"),
                         .init(name: "json", value: "1"), .init(name: "page_size", value: "20"),
                         .init(name: "fields", value: "code,product_name,brands,nutriments,serving_quantity,serving_size")]
        return c?.url
    }
    static func offProductURL(_ code: String) -> URL? {
        guard !code.isEmpty, code.allSatisfy(\.isNumber) else { return nil }
        return URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=code,product_name,brands,nutriments,serving_quantity,serving_size")
    }
    static func usdaSearchURL(_ q: String, key: String) -> URL? {
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")
        c?.queryItems = [.init(name: "query", value: q), .init(name: "pageSize", value: "15"),
                         .init(name: "dataType", value: "Foundation,SR Legacy,Survey (FNDDS),Branded"), .init(name: "api_key", value: key.isEmpty ? "DEMO_KEY" : key)]
        return c?.url
    }
    static func usdaBarcodeURL(_ code: String, key: String) -> URL {
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")!
        c.queryItems = [.init(name: "query", value: code), .init(name: "pageSize", value: "5"), .init(name: "dataType", value: "Branded"),
                        .init(name: "api_key", value: key.isEmpty ? "DEMO_KEY" : key)]
        return c.url!
    }
}

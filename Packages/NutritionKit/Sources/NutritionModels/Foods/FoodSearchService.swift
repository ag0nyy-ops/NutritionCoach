import Foundation
import NutritionCore

public struct FoodSearchResult: Sendable {
    public var candidates: [FoodCandidate]
    /// Per-source problems ("Open Food Facts: timed out"), so one slow database doesn't hide the other's results.
    public var errors: [String]
}

/// Open Food Facts + USDA FoodData Central, merged. Free, keyless OFF; USDA uses the key from Settings
/// (DEMO_KEY, which is rate-limited, when none is set).
public actor FoodSearchService {
    public static let shared = FoodSearchService()

    private let session: URLSession
    private var cache: [String: (at: Date, result: FoodSearchResult)] = [:]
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

    public func search(_ query: String, usdaKey: String) async -> FoodSearchResult {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return FoodSearchResult(candidates: [], errors: []) }
        let key = q.lowercased() + "|" + (usdaKey.isEmpty ? "demo" : "key")
        if let hit = cache[key], Date().timeIntervalSince(hit.at) < ttl { return hit.result }

        async let off = fetch(Self.offSearchURL(q), parse: FoodAPI.parseOFFSearch, label: "Open Food Facts")
        async let usda = fetch(Self.usdaSearchURL(q, key: usdaKey), parse: FoodAPI.parseUSDASearch, label: "USDA")
        let (o, u) = await (off, usda)
        let result = FoodSearchResult(candidates: o.0 + u.0, errors: [o.1, u.1].compactMap { $0 })
        if result.errors.isEmpty || !result.candidates.isEmpty { cache[key] = (Date(), result) }
        return result
    }

    /// Open Food Facts first, then USDA branded, as the spec describes.
    public func lookup(barcode: String, usdaKey: String) async -> FoodCandidate? {
        let code = barcode.trimmingCharacters(in: .whitespaces)
        if let url = Self.offProductURL(code),
           let data = try? await session.data(from: url).0, let c = FoodAPI.parseOFFProduct(data) { return c }
        let q = FoodAPI.parseUSDASearch((try? await session.data(from: Self.usdaBarcodeURL(code, key: usdaKey)).0) ?? Data())
        return q.first { ($0.barcode ?? "").drop(while: { $0 == "0" }) == code.drop(while: { $0 == "0" }) }
    }

    private func fetch(_ url: URL?, parse: (Data) -> [FoodCandidate], label: String) async -> ([FoodCandidate], String?) {
        guard let url else { return ([], nil) }
        do {
            let (data, resp) = try await session.data(from: url)
            if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return ([], "\(label): \(http.statusCode == 429 ? "rate limited" : "error \(http.statusCode)")")
            }
            return (parse(data), nil)
        } catch is CancellationError {
            return ([], nil)
        } catch {
            return ([], "\(label): \((error as? URLError)?.code == .timedOut ? "timed out" : "unavailable")")
        }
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

import Foundation
import NutritionCore

/// Why a food database request failed without an answer.
public enum FoodNetworkError: Error, Equatable {
    case rateLimited                 // 429, retries used up or the wait asked for is too long to sit through
    case circuitOpen                 // the host has been failing; not asked again until its cool-down ends
    case http(Int)
    case badResponse                 // a 200 that is not JSON (a captive portal, an error page)
}

/// Stops calling a host that keeps failing. `threshold` failures in a row, or one rate-limit answer, open it for a cool-down that doubles
/// each time it re-opens (at least the server's Retry-After, at most `maxOpen`). After the cool-down one request is let through:
/// success closes it, another failure opens it again. While it is open, search runs on the on-device index alone.
struct CircuitBreaker {
    var threshold = 3
    var baseOpen: TimeInterval = 30
    var maxOpen: TimeInterval = 3600
    private(set) var failures = 0
    private(set) var trips = 0
    private(set) var openUntil: Date?

    /// True when a request may go out. After the cool-down it lets one probe through, then holds the rest for `probe` seconds until that one reports back.
    var probe: TimeInterval = 10
    mutating func allows(_ now: Date) -> Bool {
        guard let until = openUntil else { return true }
        guard now >= until else { return false }
        openUntil = now.addingTimeInterval(probe)
        return true
    }
    mutating func success() { failures = 0; trips = 0; openUntil = nil }
    /// `retryAfter` non-nil = the server said it is rate limiting (0 when it gave no time).
    mutating func failure(_ now: Date, retryAfter: TimeInterval? = nil) {
        failures += 1
        guard failures >= threshold || retryAfter != nil || openUntil != nil else { return }
        openUntil = now.addingTimeInterval(min(maxOpen, max(retryAfter ?? 0, baseOpen * pow(2, Double(trips)))))
        trips += 1; failures = 0
    }
}

/// The network side of food search: Open Food Facts and USDA FoodData Central. Free, keyless OFF; USDA uses `SharedStore.usdaKey`
/// (DEMO_KEY, which is rate-limited, when none is set). Ranking and merging live in `FoodSearchEngine`.
///
/// Every request has a 9 s timeout and is cancelled with its task (a superseded search cancels its requests). A 429 or 5xx is retried
/// up to twice with exponential backoff (the server's Retry-After when it is short); a host that keeps failing is cut off by its
/// `CircuitBreaker`. A failure throws, and the engine then shows what the on-device index has.
public actor FoodSearchService {
    public static let shared = FoodSearchService()

    private let session: URLSession
    private var cache: [String: (at: Date, result: [FoodCandidate])] = [:]
    private let ttl: TimeInterval = 600
    private var breakers: [String: CircuitBreaker] = [:]
    private let backoff: TimeInterval
    static let timeout: TimeInterval = 9
    static let maxRetries = 2
    /// The longest a search waits before a retry; a longer Retry-After opens the breaker instead.
    static let maxWait: TimeInterval = 2

    /// `backoff` is the first retry delay (doubles per attempt, +-20% jitter); tests shorten it.
    public init(session: URLSession? = nil, backoff: TimeInterval = 0.5) {
        self.backoff = backoff
        if let session { self.session = session } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = Self.timeout
            cfg.httpAdditionalHeaders = ["User-Agent": "NutritionCoach-personal/1.0"]
            cfg.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 50 << 20)
            self.session = URLSession(configuration: cfg)
        }
    }

    /// One source's results for a query; throws when the source can't be reached (offline, timed out, rate limited).
    public func usda(_ query: String, key: String) async throws -> [FoodCandidate] {
        try await cached("usda|" + query.lowercased() + "|" + (key.isEmpty ? "demo" : "key")) { try await self.get(Self.usdaSearchURL(query), headers: Self.usdaHeaders(key), parse: FoodAPI.parseUSDASearch) }
    }
    public func openFoodFacts(_ query: String) async throws -> [FoodCandidate] {
        try await cached("off|" + query.lowercased()) {
            // The classic search carries label servings but is often switched off under load (503); the newer search service answers
            // then, without servings (those foods say "per 100 g"). Once the classic one's breaker is open this costs no time.
            // Only the server saying no (5xx, rate limit, open breaker) is a reason to ask the other one: a timeout or no connection would just fail twice.
            do { return try await self.get(Self.offSearchURL(query), parse: FoodAPI.parseOFFSearch) }
            catch is FoodNetworkError { return try await self.get(Self.offSearchFallbackURL(query), parse: FoodAPI.parseOFFSearch) }
        }
    }

    private func cached(_ key: String, _ load: () async throws -> [FoodCandidate]) async throws -> [FoodCandidate] {
        if let hit = cache[key], Date().timeIntervalSince(hit.at) < ttl { return hit.result }
        let result = try await load()
        if cache.count >= 200 { cache = cache.filter { Date().timeIntervalSince($0.value.at) < ttl }; if cache.count >= 200 { cache.removeAll() } }
        cache[key] = (Date(), result)
        return result
    }

    private func get(_ url: URL?, headers: [String: String] = [:], parse: (Data) -> [FoodCandidate]) async throws -> [FoodCandidate] {
        guard let url else { return [] }
        let data = try await fetch(url, headers: headers)
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else { throw FoodNetworkError.badResponse }       // not cached, not shown as "online, no results"
        return parse(data)
    }

    /// One GET with the timeout, retry and breaker rules above. Cancelling the calling task cancels the request or the backoff wait.
    func fetch(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        let host = (url.host ?? "") + "/" + (url.pathComponents.dropFirst().first ?? "")      // one breaker per service: OFF's search failing must not block its barcode lookups
        var attempt = 0
        while true {
            guard breakers[host, default: .init()].allows(.now) else { throw FoodNetworkError.circuitOpen }
            var request = URLRequest(url: url)
            request.timeoutInterval = Self.timeout
            for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
            let data: Data, response: URLResponse
            do { (data, response) = try await session.data(for: request) }
            catch let e as URLError where e.code == .timedOut {
                breakers[host, default: .init()].failure(.now)             // a timeout already cost 9 s: no retry. Being offline fails fast and is not the host's fault.
                throw e
            }
            let http = response as? HTTPURLResponse
            let code = http?.statusCode ?? 200
            if (200..<300).contains(code) { breakers[host, default: .init()].success(); return data }
            guard code == 429 || code >= 500 else { throw FoodNetworkError.http(code) }       // a 404 and the like: the host is fine
            let asked = http.flatMap(Self.retryAfter)
            let wait = max(asked ?? 0, backoff * pow(2, Double(attempt)) * Double.random(in: 0.8...1.2))       // never sooner than our own backoff, even for "Retry-After: 0"
            if attempt < Self.maxRetries, wait <= Self.maxWait {
                attempt += 1
                try await Task.sleep(for: .seconds(wait))
                continue
            }
            breakers[host, default: .init()].failure(.now, retryAfter: code == 429 ? (asked ?? 0) : asked)        // a 503 that names a wait is honoured too
            throw code == 429 ? FoodNetworkError.rateLimited : FoodNetworkError.http(code)
        }
    }

    /// Retry-After: seconds, or an HTTP date.
    static func retryAfter(_ http: HTTPURLResponse) -> TimeInterval? {
        guard let v = http.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return nil }
        if let s = TimeInterval(v) { return max(0, s) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: v).map { max(0, $0.timeIntervalSinceNow) }
    }

    /// Open Food Facts first, then USDA branded, as the spec describes. nil = neither knows the product.
    public func lookup(barcode: String, usdaKey: String) async -> FoodCandidate? { try? await find(barcode: barcode, usdaKey: usdaKey) }

    /// The same lookup, but throws when no source could be asked at all (so search can say it is offline instead of "no results").
    public func find(barcode: String, usdaKey: String) async throws -> FoodCandidate? {
        let code = barcode.trimmingCharacters(in: .whitespaces)
        var asked = 0, unreachable = 0
        var requests: [(URL, [String: String])] = [(Self.usdaBarcodeURL(code), Self.usdaHeaders(usdaKey))]
        if let url = Self.offProductURL(code) { requests.insert((url, [:]), at: 0) }
        for (url, headers) in requests {
            asked += 1
            do {
                let data = try await fetch(url, headers: headers)
                if let c = FoodAPI.parseOFFProduct(data) ?? FoodAPI.parseUSDASearch(data).first(where: { ($0.barcode ?? "").drop(while: { $0 == "0" }) == code.drop(while: { $0 == "0" }) }) { return c }
            }
            catch FoodNetworkError.http(let status) where status < 500 {}          // 404: the source answered, it has no such product
            catch { try Task.checkCancellation(); unreachable += 1 }
        }
        if unreachable == asked { throw URLError(.cannotConnectToHost) }
        return nil
    }

    // MARK: URLs

    static func offSearchURL(_ q: String) -> URL? {
        var c = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")
        c?.queryItems = [.init(name: "search_terms", value: q), .init(name: "search_simple", value: "1"), .init(name: "action", value: "process"),
                         .init(name: "json", value: "1"), .init(name: "page_size", value: "20"),
                         .init(name: "fields", value: "code,product_name,brands,nutriments,serving_quantity,serving_size,ingredients_text,ingredients_text_en,additives_tags,nova_group")]
        return c?.url
    }
    static func offSearchFallbackURL(_ q: String) -> URL? {
        var c = URLComponents(string: "https://search.openfoodfacts.org/search")
        c?.queryItems = [.init(name: "q", value: q), .init(name: "page_size", value: "20"), .init(name: "fields", value: "code,product_name,brands,nutriments,ingredients_text,ingredients_text_en,additives_tags,nova_group")]
        return c?.url
    }
    static func offProductURL(_ code: String) -> URL? {
        guard !code.isEmpty, code.allSatisfy(\.isNumber) else { return nil }
        return URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=code,product_name,brands,nutriments,serving_quantity,serving_size,ingredients_text,ingredients_text_en,additives_tags,nova_group")
    }
    /// The key travels in a header, never in the URL: URLs end up in the on-disk URL cache, logs and error messages.
    static func usdaHeaders(_ key: String) -> [String: String] { ["X-Api-Key": key.isEmpty ? "DEMO_KEY" : key] }
    static func usdaSearchURL(_ q: String) -> URL? {
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")
        // No dataType filter: listing "Foundation,SR Legacy,Survey (FNDDS),Branded" in a GET makes the server answer 400 Bad Request
        // (seen 2026-11-16), and those four are everything the search returns anyway (same hit count).
        c?.queryItems = [.init(name: "query", value: q), .init(name: "pageSize", value: "15")]
        return c?.url
    }
    static func usdaBarcodeURL(_ code: String) -> URL {
        var c = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")!
        c.queryItems = [.init(name: "query", value: code), .init(name: "pageSize", value: "5"), .init(name: "dataType", value: "Branded")]
        return c.url!
    }
}

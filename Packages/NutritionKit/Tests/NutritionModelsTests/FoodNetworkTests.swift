import XCTest
@testable import NutritionModels
import NutritionCore

/// Answers requests from a script instead of the network. `nil` from the handler = never answer (a hung server).
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, [String: String], Data)?)?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var stopped = 0
    static let lock = NSLock()

    static func session(_ handler: @escaping @Sendable (URLRequest) -> (Int, [String: String], Data)?) -> URLSession {
        lock.withLock { self.handler = handler; requests = []; stopped = 0 }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: cfg)
    }
    static var count: Int { lock.withLock { requests.count } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let answer = Self.lock.withLock { Self.requests.append(request); return Self.handler?(request) }
        guard let (code, headers, body) = answer else { return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { Self.lock.withLock { Self.stopped += 1 } }
}

final class FoodNetworkTests: XCTestCase {
    private let url = URL(string: "https://api.nal.usda.gov/fdc/v1/foods/search?query=rice")!

    func test_circuitBreaker() {
        let t = Date(timeIntervalSince1970: 1_000_000)
        var b = CircuitBreaker()
        b.failure(t); b.failure(t)
        XCTAssertTrue(b.allows(t), "two failures: still closed")
        b.failure(t)
        XCTAssertFalse(b.allows(t.addingTimeInterval(29)), "three in a row: open for 30 s")
        XCTAssertTrue(b.allows(t.addingTimeInterval(30)), "then one request is let through")
        XCTAssertFalse(b.allows(t.addingTimeInterval(31)), "one probe, not everything that was waiting")
        b.failure(t.addingTimeInterval(30))
        XCTAssertFalse(b.allows(t.addingTimeInterval(30 + 59)), "that one failing re-opens it at once, for twice as long")
        XCTAssertTrue(b.allows(t.addingTimeInterval(30 + 60)))
        b.success()
        b.failure(t); b.failure(t)
        XCTAssertTrue(b.allows(t), "a success starts the count again")
        // a rate limit opens it at once, for as long as the server asked (capped at an hour)
        var r = CircuitBreaker()
        r.failure(t, retryAfter: 900)
        XCTAssertFalse(r.allows(t.addingTimeInterval(899))); XCTAssertTrue(r.allows(t.addingTimeInterval(900)))
        r.failure(t, retryAfter: 86_400)
        XCTAssertTrue(r.allows(t.addingTimeInterval(3600)))
    }

    func test_retryAfterHeader() {
        func after(_ v: String) -> TimeInterval? { FoodSearchService.retryAfter(HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": v])!) }
        XCTAssertEqual(after("120"), 120)
        XCTAssertEqual(after("Wed, 21 Oct 2015 07:28:00 GMT"), 0, "a date in the past is no wait")
        XCTAssertNil(after("soon"))
    }

    func test_shortRetryAfterIsWaitedOutThenSucceeds() async throws {
        let session = StubProtocol.session { _ in StubProtocol.requests.count == 1 ? (429, ["Retry-After": "0"], Data()) : (200, [:], Data("ok".utf8)) }
        let data = try await FoodSearchService(session: session, backoff: 0.01).fetch(url)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "ok")
        XCTAssertEqual(StubProtocol.count, 2)
        XCTAssertEqual(StubProtocol.requests.first?.timeoutInterval, 9, "every request carries the 9 s timeout")
    }

    func test_serverErrorsBackOffThenGiveUp() async {
        let session = StubProtocol.session { _ in (503, [:], Data()) }
        let service = FoodSearchService(session: session, backoff: 0.01)
        do { _ = try await service.fetch(url); XCTFail("should throw") } catch { XCTAssertEqual(error as? FoodNetworkError, .http(503)) }
        XCTAssertEqual(StubProtocol.count, 3, "one request and two retries")
    }

    func test_longRateLimitOpensTheBreakerAndStopsCallingThatHost() async {
        let session = StubProtocol.session { _ in (429, ["Retry-After": "120"], Data()) }
        let service = FoodSearchService(session: session, backoff: 0.01)
        do { _ = try await service.fetch(url); XCTFail("should throw") } catch { XCTAssertEqual(error as? FoodNetworkError, .rateLimited) }
        XCTAssertEqual(StubProtocol.count, 1, "two minutes is too long to wait inside a search: no retry")
        do { _ = try await service.fetch(url); XCTFail("should throw") } catch { XCTAssertEqual(error as? FoodNetworkError, .circuitOpen) }
        do { _ = try await service.usda("rice", key: "k"); XCTFail("should throw") } catch { XCTAssertEqual(error as? FoodNetworkError, .circuitOpen) }
        XCTAssertEqual(StubProtocol.count, 1, "the open breaker answers without touching the network")
        // another service is not affected (its 429s here are its own first requests: the classic search, then the fallback search)
        do { _ = try await service.openFoodFacts("rice") } catch { XCTAssertEqual(error as? FoodNetworkError, .rateLimited) }
        XCTAssertEqual(StubProtocol.count, 3)
    }

    func test_openFoodFactsFallsBackToItsOtherSearchAndBarcodesKeepWorking() async throws {
        let hits = #"{"hits":[{"code":"0894700010137","brands":["Chobani"],"product_name":"Nonfat Greek Yogurt","nutriments":{"energy-kcal_100g":59,"proteins_100g":10,"carbohydrates_100g":3.6,"fat_100g":0}}]}"#
        let product = #"{"status":1,"product":{"code":"3017620422003","product_name":"Nutella","brands":"Ferrero","nutriments":{"energy-kcal_100g":539}}}"#
        let session = StubProtocol.session { r in
            switch (r.url!.host!, r.url!.path) {
            case ("world.openfoodfacts.org", "/cgi/search.pl"): (503, [:], Data("<html>Page temporarily unavailable".utf8))
            case ("search.openfoodfacts.org", _): (200, [:], Data(hits.utf8))
            default: (200, [:], Data(product.utf8))
            }
        }
        let service = FoodSearchService(session: session, backoff: 0.01)
        let foods = try await service.openFoodFacts("greek yogurt")
        XCTAssertEqual(foods.first?.name, "Nonfat Greek Yogurt"); XCTAssertEqual(foods.first?.brand, "Chobani")
        XCTAssertEqual(foods.first?.serving.isPer100g, true, "that search has no label serving: the food says per 100 g")
        let found = await service.lookup(barcode: "3017620422003", usdaKey: "")
        XCTAssertEqual(found?.name, "Nutella", "the search being down does not block the product lookup on the same host")
    }

    func test_usdaKeyIsSentInAHeaderNeverInTheURL() async throws {
        let session = StubProtocol.session { _ in (200, [:], Data(#"{"foods":[]}"#.utf8)) }
        let service = FoodSearchService(session: session, backoff: 0.01)
        _ = try await service.usda("rice", key: "abc123")
        _ = await service.lookup(barcode: "0012345678905", usdaKey: "abc123")
        let usda = StubProtocol.requests.filter { $0.url?.host == "api.nal.usda.gov" }
        XCTAssertEqual(usda.count, 2)
        for r in usda {
            XCTAssertEqual(r.value(forHTTPHeaderField: "X-Api-Key"), "abc123")
            XCTAssertFalse(r.url!.absoluteString.contains("abc123"))
        }
        XCTAssertTrue(StubProtocol.requests.filter { $0.url?.host != "api.nal.usda.gov" }.allSatisfy { $0.value(forHTTPHeaderField: "X-Api-Key") == nil }, "the key goes to USDA only")
    }

    func test_barcodeLookupTellsUnreachableFromUnknownAndJunkIsNotAnAnswer() async throws {
        let unknown = FoodSearchService(session: StubProtocol.session { r in r.url!.host == "api.nal.usda.gov" ? (200, [:], Data(#"{"foods":[]}"#.utf8)) : (404, [:], Data()) }, backoff: 0.01)
        let none = try await unknown.find(barcode: "0012345678905", usdaKey: "")
        XCTAssertNil(none, "both sources answered: no such product")
        let down = FoodSearchService(session: StubProtocol.session { _ in (503, [:], Data()) }, backoff: 0.01)
        do { _ = try await down.find(barcode: "0012345678905", usdaKey: ""); XCTFail("should throw") } catch {}
        let portal = FoodSearchService(session: StubProtocol.session { _ in (200, [:], Data("<html>Sign in to Wi-Fi</html>".utf8)) }, backoff: 0.01)
        do { _ = try await portal.usda("rice", key: ""); XCTFail("should throw") } catch { XCTAssertEqual(error as? FoodNetworkError, .badResponse) }
    }

    func test_fallbackSearchIsNotTriedWhenTheNetworkItselfIsDown() async {
        let session = StubProtocol.session { _ in nil }
        let service = FoodSearchService(session: session, backoff: 0.01)
        let task = Task { try await service.openFoodFacts("rice") }
        try? await Task.sleep(for: .milliseconds(200)); task.cancel(); _ = try? await task.value
        XCTAssertEqual(StubProtocol.count, 1, "a request that got no answer is not repeated against the other search")
    }

    func test_aMissingProductIsNotAHostFailure() async {
        let session = StubProtocol.session { _ in (404, [:], Data()) }
        let service = FoodSearchService(session: session, backoff: 0.01)
        for _ in 0..<5 { do { _ = try await service.fetch(url); XCTFail("should throw") } catch { XCTAssertEqual(error as? FoodNetworkError, .http(404)) } }
        XCTAssertEqual(StubProtocol.count, 5, "no retries and the breaker stays closed")
    }

    func test_cancellingTheSearchCancelsItsRequest() async throws {
        let session = StubProtocol.session { _ in nil }                                   // the server never answers
        let service = FoodSearchService(session: session, backoff: 0.01)
        let task = Task { try await service.usda("rice", key: "k") }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(StubProtocol.count, 1)
        task.cancel()
        let started = Date()
        do { _ = try await task.value; XCTFail("should throw") } catch { XCTAssertEqual((error as? URLError)?.code, .cancelled) }
        XCTAssertLessThan(Date().timeIntervalSince(started), 1, "it ends at once, not at the timeout")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubProtocol.lock.withLock { StubProtocol.stopped }, 1, "the request itself was stopped")
    }
}

/// The real servers. Not part of the default run: `LIVE_API_TESTS=1 swift test --filter LiveEndpointTests`
/// (USDA uses `USDA_FDC_API_KEY` from the environment, else DEMO_KEY, which allows 30 requests an hour).
final class LiveEndpointTests: XCTestCase {
    private let service = FoodSearchService()
    private var key: String { ProcessInfo.processInfo.environment["USDA_FDC_API_KEY"] ?? "" }
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_API_TESTS"] == "1", "set LIVE_API_TESTS=1 to call USDA and Open Food Facts")
    }

    func test_usdaSearch() async throws {
        let foods = try await service.usda("cheddar cheese", key: key)
        XCTAssertGreaterThan(foods.count, 3)
        let cheese = try XCTUnwrap(foods.first { $0.name.localizedCaseInsensitiveContains("cheddar") })
        XCTAssertEqual(cheese.source, .usda); XCTAssertNotNil(cheese.externalID)
        XCTAssertEqual(cheese.per100g.kcal, 400, accuracy: 120, cheese.name)
        XCTAssertTrue(foods.contains { !$0.serving.isPer100g }, "some result carries a serving from the source")
    }

    func test_openFoodFactsSearch() async throws {
        let foods = try await service.openFoodFacts("nutella")
        let nutella = try XCTUnwrap(foods.first { $0.name.localizedCaseInsensitiveContains("nutella") }, "\(foods.map(\.name))")
        XCTAssertEqual(nutella.source, .off)
        XCTAssertEqual(nutella.per100g.kcal, 539, accuracy: 40)
    }

    /// The whole path the app uses: the shipped index, the USDA source, the engine's merge and ranking.
    func test_usdaResultsRankThroughTheEngine() async throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let index = try LocalFoodIndex(base: LocalFoodIndex(readOnly: repo.appending(path: "App/Resources/foods.sqlite").path))
        let engine = FoodSearchEngine(index: index)
        for (query, word) in [("cheddar cheese", "cheddar"), ("chiken breast", "chicken"), ("fairlife chocolate milk", "fairlife")] {
            let before = index.count
            var last: SearchResults?
            for await r in engine.results(for: query, library: [], remote: [USDASource(key: key)], debounce: .zero) { last = r }
            let results = try XCTUnwrap(last)
            XCTAssertEqual(results.network, .online, query)
            let top = results.ranked.prefix(5).map { "\($0.row.name) [\($0.row.brand)] \($0.row.key)" }
            print("LIVE \(query): cached \(index.count - before) new; top: \(top)")
            XCTAssertTrue((results.ranked.first.map { ($0.row.name + " " + $0.row.brand).localizedCaseInsensitiveContains(word) }) ?? false, "\(query): \(top)")
            XCTAssertTrue(results.ranked.prefix(40).contains { $0.row.key.hasPrefix("usda:") }, query)
            XCTAssertEqual(Set(results.ranked.map(\.row.key)).count, results.ranked.count, "no duplicate rows after the merge")
        }
    }

    /// The real URLSession gives up on a host that never answers at the 9 s timeout, and that counts against its breaker.
    func test_timeoutFiresAtNineSeconds() async {
        let started = Date()
        do { _ = try await service.fetch(URL(string: "https://10.255.255.1/fdc")!); XCTFail("should time out") }
        catch { XCTAssertEqual((error as? URLError)?.code, .timedOut, "\(error)") }
        XCTAssertEqual(Date().timeIntervalSince(started), 9, accuracy: 2)
    }

    func test_barcodeLookup() async throws {
        let found = await service.lookup(barcode: "3017620422003", usdaKey: key)                        // Open Food Facts
        let nutella = try XCTUnwrap(found)
        XCTAssertTrue(nutella.name.localizedCaseInsensitiveContains("nutella"), nutella.name)
        XCTAssertEqual(nutella.per100g.kcal, 539, accuracy: 40)
        let none = await service.lookup(barcode: "0000000000017", usdaKey: key)                         // unknown to both: nil, not an error
        XCTAssertNil(none)
    }
}

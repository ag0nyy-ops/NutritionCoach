import XCTest
@testable import NutritionCore

/// The grocery database (tools/fooddb) layered between the bundled foods and the cache, as the app opens it. The fixture is the
/// made-up products of tools/fooddb/tests (rebuild with tools/fooddb/make_fixture.py).
final class GroceryIndexTests: XCTestCase {
    static let fixture = Bundle.module.url(forResource: "grocery-fixture", withExtension: "sqlite", subdirectory: "Golden")!

    func layered() throws -> LocalFoodIndex {
        let bundled = try LocalFoodIndex(readOnly: SearchFixture.shipped.path)
        let grocery = try LocalFoodIndex(readOnly: Self.fixture.path, base: bundled, hiding: [.branded])
        return try LocalFoodIndex(base: grocery)
    }

    func test_gtin() {
        XCTAssertTrue(GTIN.isValid("036000291452"))
        XCTAssertFalse(GTIN.isValid("036000291453"))
        XCTAssertTrue(GTIN.isValid("4006381333931"))
        XCTAssertEqual(GTIN.upcEToUPCA("04252614"), "042100005264")
        XCTAssertEqual(GTIN.upcEToUPCA("01234531"), "012300000451")
        XCTAssertNil(GTIN.upcEToUPCA("01234515"))                          // bad check digit
        XCTAssertEqual(GTIN.lookupKeys("0036000291452"), ["36000291452"])
        XCTAssertEqual(GTIN.lookupKeys("04252614"), ["4252614", "42100005264"])
    }

    func test_labelDetail() throws {
        let index = try layered()
        XCTAssertEqual(index.labelDetail(key: "usda:1")?.ingredients, "MILLED CORN, SUGAR, SALT")
        let bar = index.labelDetail(key: "off:42100005264")
        XCTAssertEqual(bar?.additives, ["e322", "e500ii"])
        XCTAssertEqual(bar?.nova, 4)
        XCTAssertNil(index.labelDetail(key: "nope"))
    }

    func test_barcodes() throws {
        let index = try layered()
        let flakes = try XCTUnwrap(index.food(barcode: "036000291452"))
        XCTAssertEqual(flakes.name, "Corn Flakes"); XCTAssertEqual(flakes.source, .usda); XCTAssertEqual(flakes.externalID, "1")
        XCTAssertEqual(flakes.micros["vitaminC"] ?? 0, 21.4, accuracy: 0.001)   // filled in from Open Food Facts
        XCTAssertEqual(index.food(barcode: "0078742000014")?.externalID, "1")    // another box size of the same cereal
        let bar = try XCTUnwrap(index.food(barcode: "04252614"))                 // UPC-E as printed on a small package
        XCTAssertEqual(bar.source, .off); XCTAssertEqual(bar.externalID, "42100005264"); XCTAssertEqual(bar.per100g.kcal, 450)
        XCTAssertEqual(bar.servingGrams, 40, accuracy: 0.01)
        XCTAssertNil(index.food(barcode: "5000000000000"))
    }

    func test_search_and_sources() throws {
        let index = try layered()
        XCTAssertTrue(index.candidates(match: "corn flake", limit: 50).contains { $0.key == "usda:1" })
        XCTAssertTrue(index.sources.contains { $0.name == "Open Food Facts" && $0.license.contains("ODbL") })
        XCTAssertTrue(index.sources.contains { $0.name.contains("MenuStat") })   // the bundle's sources stay listed
        XCTAssertEqual(index.groceryVersion, 7)
        XCTAssertFalse(index.chains.isEmpty)                                     // chain menus still come from the bundle
    }

    /// The bundle's own branded foods are hidden under the grocery layer (it has newer copies of every product with a barcode).
    func test_hides_bundled_branded() throws {
        let index = try layered()
        let bundledOnly = try LocalFoodIndex(base: LocalFoodIndex(readOnly: SearchFixture.shipped.path))
        XCTAssertFalse(bundledOnly.candidates(match: "cheerios", kinds: [.branded], limit: 20).isEmpty)
        XCTAssertTrue(index.candidates(match: "cheerios", kinds: [.branded], limit: 20).isEmpty)
    }
}

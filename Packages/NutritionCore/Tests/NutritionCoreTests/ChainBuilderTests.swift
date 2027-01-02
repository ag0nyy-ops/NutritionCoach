import XCTest
@testable import NutritionCore

final class ChainBuilderTests: XCTestCase {
    private func load(_ chain: String) throws -> ChainBuilderMenu {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("data/chains/\(chain).json")
        return try ChainBuilderMenu(json: Data(contentsOf: url))
    }
    private func pick(_ m: ChainBuilderMenu, _ g: String, _ n: String) -> (BuilderGroup, BuilderComponent) {
        let grp = m.groups.first { $0.name == g }!; return (grp, grp.components.first { $0.name == n }!)
    }

    func test_subwayTakesSeveralMeatsAndCheesesButOneBread() throws {
        let m = try load("subway"); var s = BuilderState()
        for n in ["Genoa Salami", "Pepperoni", "Black Forest Ham"] { let (g, c) = pick(m, "proteins", n); s.add(c, in: g) }
        for n in ["Provolone", "American"] { let (g, c) = pick(m, "cheese", n); s.add(c, in: g) }
        let (bg, b1) = pick(m, "breads", "6in Artisan Italian Bread"); let (_, b2) = pick(m, "breads", "6in Hearty Multigrain Bread")
        s.add(b1, in: bg); s.add(b2, in: bg)
        XCTAssertEqual(s.amounts.count, 6)                       // 3 meats + 2 cheeses + 1 bread
        XCTAssertEqual(s.amount(of: b1), 0); XCTAssertEqual(s.amount(of: b2), 1)
        XCTAssertEqual(s.total(in: m).kcal, 70 + 80 + 70 + 90 + 80 + 200)   // starts at regular
    }
    func test_footlongDoublesAndStepsTouchOnlyThatNumber() throws {
        let m = try load("subway"); var s = BuilderState(); let (g, ham) = pick(m, "proteins", "Black Forest Ham")
        s.add(ham, in: g); s.step(ham, by: 1); XCTAssertEqual(s.amount(of: ham), 2)
        s.sizeFactor = 2; XCTAssertEqual(s.total(in: m).kcal, 70 * 2 * 2)
        s.step(ham, by: -1); s.step(ham, by: -1); XCTAssertEqual(s.amount(of: ham), 0); XCTAssertTrue(s.amounts.isEmpty)
    }
    func test_chipotleBowlTakesTwoMeatsAndTypedAmounts() throws {
        let m = try load("chipotle"); var s = BuilderState()
        let (g, ch) = pick(m, "protein", "Chicken"); let (_, st) = pick(m, "protein", "Steak")
        s.add(ch, in: g); s.add(st, in: g); s.set(st, to: BuilderState.parseAmount("1,5")!)
        XCTAssertEqual(s.total(in: m).kcal, 180 + 150 * 1.5, accuracy: 0.001)
        s.set(ch, to: 500); XCTAssertEqual(s.amount(of: ch), 20)
        XCTAssertNil(BuilderState.parseAmount("abc")); s.set(ch, to: 0); XCTAssertEqual(s.amount(of: ch), 0)
    }
}

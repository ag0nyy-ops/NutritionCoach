import XCTest
@testable import NutritionCore

final class SummaryLayoutTests: XCTestCase {
    func test_defaultLayoutIsRingsTrendWeightExpenditure() {
        XCTAssertEqual(SummaryLayout.defaultCards().map(\.kind), [.rings, .trendWeight, .expenditure])
        XCTAssertTrue(SummaryLayout.defaultCards().allSatisfy { $0.size == .wide })
    }

    func test_sizesPerKind() {
        XCTAssertEqual(SummaryLayout.allowedSizes(.bodyFat), [.small, .wide])
        XCTAssertEqual(SummaryLayout.allowedSizes(.leanMass), [.small, .wide])
        XCTAssertEqual(SummaryLayout.allowedSizes(.weightAndBody), [.large])
        XCTAssertEqual(SummaryLayout.allowedSizes(.rings), [.wide])
        // an invalid size request falls back to the kind's default
        XCTAssertEqual(SummaryCardConfig(kind: .rings, size: .small).size, .wide)
        XCTAssertEqual(SummaryCardConfig(kind: .bodyFat).size, .small)
    }

    func test_smallCardsPairUp_wideAndLargeTakeARow() {
        let cards = [SummaryCardConfig(kind: .rings), .init(kind: .bodyFat), .init(kind: .leanMass), .init(kind: .weightAndBody), .init(kind: .expenditure)]
        XCTAssertEqual(SummaryLayout.rows(cards).map { $0.map(\.kind) }, [[.rings], [.bodyFat, .leanMass], [.weightAndBody], [.expenditure]])
    }
    func test_aLoneSmallCardKeepsHalfARow_andWideVersionsFillOne() {
        let cards = [SummaryCardConfig(kind: .bodyFat), .init(kind: .trendWeight), .init(kind: .leanMass, size: .wide), .init(kind: .bodyFat)]
        XCTAssertEqual(SummaryLayout.rows(cards).map { $0.map(\.kind) }, [[.bodyFat], [.trendWeight], [.leanMass], [.bodyFat]])
        let two = [SummaryCardConfig(kind: .bodyFat, size: .wide), .init(kind: .leanMass, size: .wide)]
        XCTAssertEqual(SummaryLayout.rows(two).map(\.count), [1, 1])
    }

    func test_addCardOffersOnlyWhatIsNotThereYet() {
        let have = SummaryLayout.defaultCards()
        let offered = SummaryLayout.available(excluding: have)
        XCTAssertFalse(offered.contains(.rings)); XCTAssertFalse(offered.contains(.trendWeight)); XCTAssertFalse(offered.contains(.expenditure))
        XCTAssertTrue(offered.contains(.bodyFat) && offered.contains(.leanMass) && offered.contains(.weightAndBody) && offered.contains(.activityRings))
        XCTAssertEqual(SummaryLayout.available(excluding: SummaryLayout.allCards()), [])
    }

    func test_persistenceRoundTripAndRepair() throws {
        let cards = SummaryLayout.allCards()
        XCTAssertEqual(SummaryLayout.decode(SummaryLayout.encode(cards)), cards)
        XCTAssertEqual(SummaryLayout.decode(nil).map(\.kind), [.rings, .trendWeight, .expenditure])
        XCTAssertEqual(SummaryLayout.decode("garbage").map(\.kind), [.rings, .trendWeight, .expenditure])
        // duplicates dropped, bad sizes repaired
        var dupes = [SummaryCardConfig(kind: .rings), SummaryCardConfig(kind: .rings)]; dupes[0].size = .small
        let fixed = SummaryLayout.decode(SummaryLayout.encode(dupes))
        XCTAssertEqual(fixed.count, 1); XCTAssertEqual(fixed[0].size, .wide)
    }

    func test_singleNumberCardsStartSmallAndPairUp() {
        for k in [SummaryCardKind.caloriesLeft, .protein, .carbs, .fat, .waterCaffeine] {
            XCTAssertEqual(SummaryCardConfig(kind: k).size, .small, "\(k)")
            XCTAssertEqual(SummaryLayout.allowedSizes(k), [.small, .wide], "\(k)")
        }
        let cards = [SummaryCardConfig(kind: .caloriesLeft), .init(kind: .protein), .init(kind: .mealsToday), .init(kind: .carbs), .init(kind: .fat)]
        XCTAssertEqual(SummaryLayout.rows(cards).map { $0.map(\.kind) }, [[.caloriesLeft, .protein], [.mealsToday], [.carbs, .fat]])
    }

    func test_mealListIsWideOnly_andOldWideCardsCanNowBeSmall() {
        XCTAssertEqual(SummaryLayout.allowedSizes(.mealsToday), [.wide])
        XCTAssertEqual(SummaryCardConfig(kind: .mealsToday, size: .small).size, .wide)
        for k in [SummaryCardKind.trendWeight, .expenditure, .stepsAndEnergy] {
            XCTAssertEqual(SummaryLayout.allowedSizes(k), [.small, .wide], "\(k)")
            XCTAssertEqual(SummaryCardConfig(kind: k).size, .wide, "\(k)")
            XCTAssertEqual(SummaryCardConfig(kind: k, size: .small).size, .small, "\(k)")
        }
    }

    func test_everyKindHasCopy_andAllCardsCoversEveryKind() {
        for k in SummaryCardKind.allCases { XCTAssertFalse(k.title.isEmpty); XCTAssertFalse(k.subtitle.isEmpty); XCTAssertFalse(k.symbol.isEmpty) }
        XCTAssertEqual(Set(SummaryLayout.allCards().map(\.kind)), Set(SummaryCardKind.allCases))
    }
}

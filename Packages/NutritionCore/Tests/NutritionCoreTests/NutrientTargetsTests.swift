import XCTest
@testable import NutritionCore

final class NutrientTargetsTests: XCTestCase {
    private let targets = NutrientTargets.defaults

    func test_everyBoardNutrientHasADefaultTarget() {
        for n in NutrientBoardGroup.allNutrients { XCTAssertNotNil(targets[n], "\(n) has no default target") }
        XCTAssertEqual(NutrientBoardGroup.electrolytes.nutrients.count, 6)
        XCTAssertEqual(NutrientBoardGroup.keyMinerals.nutrients.count, 6)
        XCTAssertEqual(NutrientBoardGroup.vitamins.nutrients.count, 13)
        XCTAssertEqual(Set(NutrientBoardGroup.allNutrients).count, NutrientBoardGroup.allNutrients.count, "a nutrient sits in two groups")
    }

    func test_defaultsMatchTheAskedRanges() {
        XCTAssertEqual(targets[.sodium], .range(1500, 2300, limit: true))
        XCTAssertEqual(targets[.potassium], .range(3000, 3400))
        XCTAssertEqual(targets[.magnesium], .atLeast(400))
        XCTAssertEqual(targets[.chloride], .atLeast(2300))
        XCTAssertEqual(targets[.calcium], .range(1000, 1300))
        XCTAssertEqual(targets[.phosphorus], .range(700, 1250))
        XCTAssertEqual(targets[.fiber], .range(25, 38))
        XCTAssertEqual(targets[.addedSugar], .atMost(36))
        XCTAssertEqual(targets[.caffeine], .atMost(400))
        // RDA / AI, males 14 to 18, in each nutrient's own unit
        XCTAssertEqual(targets[.copper]?.low, 0.89)          // 890 mcg, stored in mg
        XCTAssertEqual(targets[.selenium]?.low, 55)          // mcg
        XCTAssertEqual(targets[.vitaminD]?.low, 15)          // mcg
        XCTAssertEqual(targets[.vitaminK]?.low, 75)          // mcg
        XCTAssertEqual(targets[.biotin]?.low, 25)            // mcg
        XCTAssertEqual(Nutrient.copper.unit, .mg); XCTAssertEqual(Nutrient.biotin.unit, .mcg); XCTAssertEqual(Nutrient.iodine.unit, .mcg)
    }

    func test_overridesReplaceDefaultsAndAnEmptyOneClearsIt() {
        let t = NutrientTargets.resolved(overrides: ["sodium": .range(3000, 5000), "caffeine": NutrientTarget(), "bogus": .atLeast(1)])
        XCTAssertEqual(t[.sodium], .range(3000, 5000))
        XCTAssertNil(t[.caffeine])
        XCTAssertEqual(t[.potassium], targets[.potassium])
    }

    func test_standing() {
        func p(_ n: Nutrient, _ v: Double?) -> NutrientProgress { NutrientProgress(nutrient: n, amount: v, target: targets[n]) }
        XCTAssertEqual(p(.sodium, nil).standing, .notLogged)
        XCTAssertEqual(p(.sodium, 0).standing, .under, "a logged 0 is a real 0")
        XCTAssertEqual(p(.sodium, 1800).standing, .onTarget)
        XCTAssertEqual(p(.sodium, 2600).standing, .overLimit)
        XCTAssertEqual(p(.potassium, 3900).standing, .onTarget, "over the top of a range that isn't a limit is fine")
        XCTAssertEqual(p(.caffeine, 120).standing, .onTarget)
        XCTAssertEqual(p(.caffeine, 450).standing, .overLimit)
        XCTAssertEqual(NutrientProgress(nutrient: .transFat, amount: 1, target: nil).standing, .noTarget)
        XCTAssertEqual(p(.magnesium, 200).fraction, 0.5, accuracy: 1e-9)
        XCTAssertEqual(p(.magnesium, nil).fraction, 0)
    }

    func test_furthestUnderSort_excludesNotLoggedRows() {
        let amounts: NutrientAmounts = [
            "sodium": 2600,       // over the ceiling
            "potassium": 1500,    // 50% of 3,000
            "magnesium": 100,     // 25% of 400
            "calcium": 1100,      // on target
            "phosphorus": 0,      // logged 0: furthest under
            // chloride: not listed by anything eaten
        ]
        let rows = NutrientBoard.rows(NutrientBoardGroup.electrolytes.nutrients, amounts: amounts, targets: targets)
        XCTAssertEqual(NutrientBoard.sortedByNeed(rows).map(\.nutrient), [.phosphorus, .magnesium, .potassium, .sodium, .calcium, .chloride])
        let under = NutrientBoard.furthestUnder(rows)
        XCTAssertEqual(under.map(\.nutrient), [.phosphorus, .magnesium, .potassium])
        XCTAssertFalse(under.contains { $0.amount == nil }, "unknown is never a deficiency")
    }

    func test_nothingLoggedSortsInBoardOrder() {
        let rows = NutrientBoard.rows(NutrientBoardGroup.vitamins.nutrients, amounts: [:], targets: targets)
        XCTAssertEqual(NutrientBoard.sortedByNeed(rows).map(\.nutrient), NutrientBoardGroup.vitamins.nutrients)
        XCTAssertTrue(NutrientBoard.furthestUnder(rows).isEmpty)
    }

    func test_partialTotalsAreMarked() {
        let rows = NutrientBoard.rows([.iron], amounts: ["iron": 4], partial: ["iron"], targets: targets)
        XCTAssertTrue(rows[0].partial)
    }

    func test_targetText() {
        XCTAssertEqual(NutrientTarget.range(25, 38).text(.g), "25 to 38 g")
        XCTAssertEqual(NutrientTarget.atMost(400).text(.mg), "400 mg or under")
    }

    func test_newNutrientsAreWiredLikeTheRest() {
        XCTAssertEqual(Nutrient.chloride.healthKitName, "DietaryChloride")
        XCTAssertEqual(Nutrient.iodine.healthKitName, "DietaryIodine")
        XCTAssertEqual(Nutrient.biotin.healthKitName, "DietaryBiotin")
        XCTAssertEqual(Nutrient.byUSDAID[1088], .chloride)
        XCTAssertEqual(Nutrient.byUSDAID[1100], .iodine)
        XCTAssertEqual(Nutrient.byUSDAID[1176], .biotin)
        XCTAssertNil(Nutrient.addedSugar.healthKitName, "Health has no added sugar type: app-side only")
    }

    func test_nutrientCardsAreWideOnlyAndMapToTheirGroup() {
        for k in [SummaryCardKind.electrolytes, .keyMinerals, .vitamins] {
            XCTAssertEqual(SummaryLayout.allowedSizes(k), [.wide], "\(k)")
            XCTAssertEqual(SummaryCardConfig(kind: k, size: .small).size, .wide, "\(k)")
        }
        XCTAssertEqual(SummaryCardKind.electrolytes.nutrientGroup, .electrolytes)
        XCTAssertNil(SummaryCardKind.rings.nutrientGroup)
        // a layout saved before these cards existed still decodes unchanged
        let old = #"[{"id":"7C5E2C2A-0D35-4C55-9F43-3B1A2D9B9A11","kind":"rings","size":"wide"}]"#
        XCTAssertEqual(SummaryLayout.decode(old).map(\.kind), [.rings])
    }

    func test_nutrientCardsAreAddedOnceToAnExistingLayout() {
        let mine: [SummaryCardConfig] = [.init(kind: .rings), .init(kind: .vitamins), .init(kind: .protein)]
        let out = SummaryLayout.addingNutrientCards(mine)
        XCTAssertEqual(out.map(\.kind), [.rings, .vitamins, .protein, .electrolytes, .keyMinerals])
        XCTAssertEqual(SummaryLayout.addingNutrientCards(out).map(\.kind), out.map(\.kind))
        XCTAssertTrue(out.filter { $0.kind.nutrientGroup != nil }.allSatisfy { $0.size == .wide })
    }
}

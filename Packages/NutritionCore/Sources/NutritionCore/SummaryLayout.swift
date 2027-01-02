import Foundation

/// The Summary screen as data: which cards, in what order, at what size. Persisted as JSON; the packing into rows is pure so it can be tested.
public enum SummaryCardKind: String, Codable, CaseIterable, Sendable, Hashable {
    case rings, activityRings, trendWeight, expenditure, bodyFat, leanMass, stepsAndEnergy, weightAndBody
    /// Single numbers that pair up two to a row: calories left today, one macro each, water and caffeine from Health.
    case caloriesLeft, protein, carbs, fat, waterCaffeine
    /// Today's meals with their calories, each with its own add button.
    case mealsToday
    /// Today's nutrients against their targets, one card per group, furthest under target first.
    case electrolytes, keyMinerals, vitamins
    /// The five nutrients closest to a harmful or effective limit today; tap for the full list.
    case limits

    /// The nutrient group a nutrient card shows.
    public var nutrientGroup: NutrientBoardGroup? {
        switch self { case .electrolytes: .electrolytes; case .keyMinerals: .keyMinerals; case .vitamins: .vitamins; default: nil }
    }

    public var title: String {
        switch self {
        case .rings: "Calories & Macros"
        case .activityRings: "Activity Rings"
        case .trendWeight: "Trend Weight"
        case .expenditure: "Energy Balance"
        case .bodyFat: "Body Fat"
        case .leanMass: "Lean Mass"
        case .stepsAndEnergy: "Steps & Active Energy"
        case .weightAndBody: "Weight & Body"
        case .caloriesLeft: "Calories Left"
        case .protein: "Protein"
        case .carbs: "Carbs"
        case .fat: "Fat"
        case .waterCaffeine: "Water & Caffeine"
        case .mealsToday: "Meals Today"
        case .electrolytes: "Electrolytes"
        case .keyMinerals: "Key Minerals"
        case .vitamins: "Vitamins"
        case .limits: "Limits"
        }
    }
    public var subtitle: String {
        switch self {
        case .rings: "Today's calories and macros as rings"
        case .activityRings: "Your Fitness rings (needs Health access)"
        case .trendWeight: "Weight trend and rate"
        case .expenditure: "Eaten against expenditure"
        case .bodyFat: "Body fat trend"
        case .leanMass: "Lean mass trend"
        case .stepsAndEnergy: "Steps and active energy from Health"
        case .weightAndBody: "Trend weight, body fat and lean mass together"
        case .caloriesLeft: "What's left of today's calorie target"
        case .protein: "Protein eaten against your target"
        case .carbs: "Carbs eaten against your target"
        case .fat: "Fat eaten against your target"
        case .waterCaffeine: "Today's water and caffeine from Health"
        case .mealsToday: "Calories per meal, with quick add buttons"
        case .electrolytes: "Sodium, potassium, magnesium and more against your targets"
        case .keyMinerals: "Iron, zinc, copper, manganese, selenium and iodine"
        case .vitamins: "A, C, D, E, K and the B vitamins against your targets"
        case .limits: "What is closest to a harmful or effective limit today"
        }
    }
    public var symbol: String {
        switch self {
        case .rings: "circle.circle"
        case .activityRings: "figure.run.circle"
        case .trendWeight: "scalemass.fill"
        case .expenditure: "flame.fill"
        case .bodyFat: "percent"
        case .leanMass: "figure.strengthtraining.traditional"
        case .stepsAndEnergy: "figure.walk"
        case .weightAndBody: "square.grid.2x2.fill"
        case .caloriesLeft: "flame.fill"
        case .protein: "fish.fill"
        case .carbs: "leaf.fill"
        case .fat: "drop.fill"
        case .waterCaffeine: "waterbottle.fill"
        case .mealsToday: "fork.knife"
        case .electrolytes: "bolt.heart.fill"
        case .keyMinerals: "diamond.fill"
        case .vitamins: "pills.fill"
        case .limits: "exclamationmark.triangle.fill"
        }
    }
}

public enum SummaryCardSize: String, Codable, CaseIterable, Sendable, Hashable {
    /// 1 x 1: half the width.
    case small
    /// 2 x 1: full width.
    case wide
    /// 2 x 2: full width, taller.
    case large
    public var title: String { switch self { case .small: "Small"; case .wide: "Wide"; case .large: "Large" } }
}

public struct SummaryCardConfig: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var kind: SummaryCardKind
    public var size: SummaryCardSize
    public init(kind: SummaryCardKind, size: SummaryCardSize? = nil) {
        self.kind = kind
        self.size = size.flatMap { SummaryLayout.allowedSizes(kind).contains($0) ? $0 : nil } ?? SummaryLayout.defaultSize(kind)
    }
}

public enum SummaryLayout {
    /// The rings, the activity rings, the meal list and the nutrient cards (one row per nutrient) need the full width; the combined card is large; every other card can be a half-width
    /// tile or a full-width card.
    public static func allowedSizes(_ k: SummaryCardKind) -> [SummaryCardSize] {
        switch k {
        case .rings, .activityRings, .mealsToday, .electrolytes, .keyMinerals, .vitamins, .limits: [.wide]
        case .weightAndBody: [.large]
        case .trendWeight, .expenditure, .stepsAndEnergy, .bodyFat, .leanMass, .caloriesLeft, .protein, .carbs, .fat, .waterCaffeine: [.small, .wide]
        }
    }
    /// The single-number cards start small so they pair up; the cards that were always wide stay wide by default.
    public static func defaultSize(_ k: SummaryCardKind) -> SummaryCardSize {
        switch k {
        case .weightAndBody: .large
        case .bodyFat, .leanMass, .caloriesLeft, .protein, .carbs, .fat, .waterCaffeine: .small
        default: .wide
        }
    }

    /// What a new install shows: the ring card, trend weight and expenditure.
    public static func defaultCards() -> [SummaryCardConfig] { [.init(kind: .rings), .init(kind: .trendWeight), .init(kind: .expenditure)] }
    /// Everything, for tests and screenshots (`-summaryLayoutAll`).
    public static func allCards() -> [SummaryCardConfig] {
        [.init(kind: .rings), .init(kind: .caloriesLeft), .init(kind: .protein), .init(kind: .mealsToday), .init(kind: .activityRings), .init(kind: .trendWeight),
         .init(kind: .bodyFat), .init(kind: .leanMass), .init(kind: .expenditure), .init(kind: .stepsAndEnergy), .init(kind: .waterCaffeine),
         .init(kind: .carbs), .init(kind: .fat), .init(kind: .weightAndBody), .init(kind: .electrolytes), .init(kind: .keyMinerals),
         .init(kind: .vitamins), .init(kind: .limits)]
    }

    /// The three nutrient cards, appended once to a layout that doesn't have them yet (the caller remembers that it did this, so
    /// removing a card later sticks).
    public static func addingNutrientCards(_ cards: [SummaryCardConfig]) -> [SummaryCardConfig] {
        let have = Set(cards.map(\.kind))
        return cards + [SummaryCardKind.electrolytes, .keyMinerals, .vitamins].filter { !have.contains($0) }.map { .init(kind: $0) }
    }

    /// Cards the Add Card sheet can offer: every kind not already on the screen.
    public static func available(excluding cards: [SummaryCardConfig]) -> [SummaryCardKind] {
        let have = Set(cards.map(\.kind)); return SummaryCardKind.allCards.filter { !have.contains($0) }
    }

    /// Rows for display: wide and large cards fill a row; consecutive small cards pair up two to a row; a lone small card keeps half a row.
    public static func rows(_ cards: [SummaryCardConfig]) -> [[SummaryCardConfig]] {
        var out: [[SummaryCardConfig]] = []
        var pending: SummaryCardConfig?
        for c in cards {
            if c.size == .small {
                if let p = pending { out.append([p, c]); pending = nil } else { pending = c }
            } else {
                if let p = pending { out.append([p]); pending = nil }
                out.append([c])
            }
        }
        if let p = pending { out.append([p]) }
        return out
    }

    /// Decodes a stored layout, dropping repeats of a kind and repairing sizes a kind doesn't allow. Empty / unreadable gives the default.
    public static func decode(_ json: String?) -> [SummaryCardConfig] {
        guard let json, let data = json.data(using: .utf8), let raw = try? JSONDecoder().decode([SummaryCardConfig].self, from: data) else { return defaultCards() }
        var seen = Set<SummaryCardKind>()
        return raw.compactMap { c in
            guard seen.insert(c.kind).inserted else { return nil }
            var c = c; if !allowedSizes(c.kind).contains(c.size) { c.size = defaultSize(c.kind) }; return c
        }
    }
    public static func encode(_ cards: [SummaryCardConfig]) -> String { (try? JSONEncoder().encode(cards)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]" }
}

extension SummaryCardKind { public static var allCards: [SummaryCardKind] { allCases } }

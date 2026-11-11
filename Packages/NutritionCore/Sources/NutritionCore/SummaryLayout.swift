import Foundation

/// The Summary screen as data: which cards, in what order, at what size. Persisted as JSON; the packing into rows is pure so it can be tested.
public enum SummaryCardKind: String, Codable, CaseIterable, Sendable, Hashable {
    case rings, activityRings, trendWeight, expenditure, bodyFat, leanMass, stepsAndEnergy, weightAndBody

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
    /// Body fat and lean mass can be small or wide; the combined card is large; everything else is one wide card.
    public static func allowedSizes(_ k: SummaryCardKind) -> [SummaryCardSize] {
        switch k { case .bodyFat, .leanMass: [.small, .wide]; case .weightAndBody: [.large]; default: [.wide] }
    }
    public static func defaultSize(_ k: SummaryCardKind) -> SummaryCardSize { k == .weightAndBody ? .large : (k == .bodyFat || k == .leanMass ? .small : .wide) }

    /// What a new install shows: the ring card, trend weight and expenditure.
    public static func defaultCards() -> [SummaryCardConfig] { [.init(kind: .rings), .init(kind: .trendWeight), .init(kind: .expenditure)] }
    /// Everything, for tests and screenshots (`-summaryLayoutAll`).
    public static func allCards() -> [SummaryCardConfig] {
        [.init(kind: .rings), .init(kind: .activityRings), .init(kind: .trendWeight), .init(kind: .bodyFat), .init(kind: .leanMass), .init(kind: .expenditure), .init(kind: .stepsAndEnergy), .init(kind: .weightAndBody)]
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

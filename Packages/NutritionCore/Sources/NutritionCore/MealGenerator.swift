import Foundation

/// What one meal may spend. `room` is the calories left for this meal after later meals are held back and the one-meal cap is applied.
public struct MealBudget: Sendable, Equatable {
    public var targetKcal: Double            // the day's calorie target (already at or above the coach floor)
    public var eatenKcal: Double
    public var heldBackKcal: Double          // later meals' share of the day
    public var capShare = 0.4                // no single meal over this share of the day
    public var proteinTarget: Double?
    public var eatenProtein = 0.0
    public var proteinCeilingShare = 1.2     // protein past 120% of the target is wasted
    public init(targetKcal: Double, eatenKcal: Double, heldBackKcal: Double, proteinTarget: Double? = nil, eatenProtein: Double = 0) {
        self.targetKcal = targetKcal; self.eatenKcal = eatenKcal; self.heldBackKcal = heldBackKcal
        self.proteinTarget = proteinTarget; self.eatenProtein = eatenProtein
    }
    public var remaining: Double { max(0, targetKcal - eatenKcal) }
    public var room: Double { max(0, min(targetKcal * capShare, remaining - heldBackKcal)) }
    /// Protein this meal can add before the day passes the soft ceiling.
    public var proteinRoom: Double? { proteinTarget.map { max(0, $0 * proteinCeilingShare - eatenProtein) } }
    /// What the day has left after a meal of `kcal`.
    public func leftAfter(_ kcal: Double) -> Double { max(0, remaining - kcal) }

    /// Default split of the day when there is no history: the share of the target each meal is expected to take.
    public static func defaultShare(_ mealIndex: Int) -> Double { [0.25, 0.30, 0.35, 0.10][min(max(mealIndex, 0), 3)] }
}

/// "Fit it": the smallest low-regret change that brings a build back inside the room.
public struct FitSuggestion: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case drop, lighter(from: Double, to: Double) }
    public let component: BuilderComponent
    public let kind: Kind
    public let savedKcal: Double
    public let fits: Bool
    public var text: String {
        let n = Int(savedKcal.rounded())
        switch kind {
        case .drop: return "drop the \(component.name.lowercased()): −\(n) kcal" + (fits ? ", fits" : "")
        case .lighter(let a, let b): return "go lighter on \(component.name.lowercased()) (\(Self.f(a)) → \(Self.f(b))): −\(n) kcal" + (fits ? ", fits" : "")
        }
    }
    private static func f(_ a: Double) -> String { a.formatted(.number.precision(.fractionLength(0...2))) }
}

public enum MealGenerator {
    /// Items the user can take away without changing what the dish is: everything except the single-choice base.
    private static func removable(_ menu: ChainBuilderMenu, _ s: BuilderState) -> [(BuilderComponent, Double)] {
        menu.groups.filter(\.allowsMultiple).flatMap { g in g.components.compactMap { c in s.amount(of: c) > 0 ? (c, s.amount(of: c)) : nil } }
    }

    /// Score each candidate by what it saves against what it costs; protein is the last thing cut under the ceiling, and the first once past it.
    public static func fitSuggestion(menu: ChainBuilderMenu, state s: BuilderState, budget: MealBudget) -> FitSuggestion? {
        let total = s.total(in: menu), over = total.kcal - budget.room
        guard over > 0.5 else { return nil }
        let pastCeiling = budget.proteinRoom.map { total.protein > $0 } ?? false
        var best: (FitSuggestion, Double)?
        for (c, a) in removable(menu, s) {
            let newA = a >= 2 ? a - 1 : 0
            let saved = c.nutrition.kcal * s.sizeFactor * (a - newA)
            let lostP = c.nutrition.protein * s.sizeFactor * (a - newA)
            guard saved > 0 else { continue }
            let fits = saved >= over
            // lower is better: protein lost per kcal saved; past the ceiling the protein itself counts in favour of cutting it
            let cost = (pastCeiling ? -lostP : lostP) / saved + (fits ? 0 : 1000 - saved)
            let sug = FitSuggestion(component: c, kind: newA == 0 ? .drop : .lighter(from: a, to: newA), savedKcal: saved, fits: fits)
            if best == nil || cost < best!.1 { best = (sug, cost) }
        }
        return best?.0
    }

    /// A build that fits `budget`. Fills the groups the chain has (single-choice groups already chosen are kept), with `seed` choosing among
    /// equal options so "Try another" gives a different one. Nil when there is no room for a real meal (under 150 kcal).
    public static func generate(menu: ChainBuilderMenu, from start: BuilderState, budget: MealBudget, seed: UInt64) -> BuilderState? {
        guard budget.room >= 150 else { return nil }
        var rng = SplitMix(seed: seed), s = start
        func pick(_ list: [BuilderComponent]) -> BuilderComponent? { list.isEmpty ? nil : list[Int(rng.next() % UInt64(list.count))] }
        func ranked(_ g: BuilderGroup) -> [BuilderComponent] {   // best protein per calorie first
            g.components.filter { $0.nutrition.kcal >= 40 }.sorted { $0.nutrition.protein / max($0.nutrition.kcal, 1) > $1.nutrition.protein / max($1.nutrition.kcal, 1) }
        }
        for g in menu.groups {
            switch g.name.lowercased() {
            case "proteins", "protein":
                let top = Array(ranked(g).prefix(6))
                if let m = pick(top) { s.add(m, in: g) }
            case "cheese": if let c = pick(g.components.filter { $0.nutrition.kcal >= 50 }) { s.add(c, in: g) }
            case "breads", "base": if g.components.allSatisfy({ s.amount(of: $0) == 0 }), let c = pick(g.components.filter { $0.nutrition.kcal >= 100 }) { s.add(c, in: g) }
            case "vegetables": for c in g.components.shuffled(using: &rng).prefix(4) { s.add(c, in: g) }
            case "condiments", "salsa": if let c = pick(g.components.filter { $0.nutrition.kcal <= 60 }) { s.add(c, in: g) }
            case "rice", "beans": if let c = pick(g.components) { s.add(c, in: g) }
            default: break
            }
        }
        // too big: apply the same cuts "Fit it" would, until it fits
        var guardCount = 0
        while s.total(in: menu).kcal > budget.room, guardCount < 30, let f = fitSuggestion(menu: menu, state: s, budget: budget) {
            switch f.kind { case .drop: s.set(f.component, to: 0); case .lighter(_, let b): s.set(f.component, to: b) }
            guardCount += 1
        }
        // room to spare and protein to gain: a double of the main meat, if it still fits under the room and the ceiling
        if let main = menu.groups.first(where: { ["proteins", "protein"].contains($0.name.lowercased()) })?.components.first(where: { s.amount(of: $0) == 1 }) {
            var t = s; t.set(main, to: 2)
            let tot = t.total(in: menu)
            if tot.kcal <= budget.room, budget.proteinRoom.map({ tot.protein <= $0 }) ?? true, s.total(in: menu).kcal < budget.room * 0.8 { s = t }
        }
        return s.total(in: menu).kcal <= budget.room ? s : nil
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

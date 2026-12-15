import Foundation

/// Editing a chain sandwich: start from its published numbers and change what is in it. The math is a difference from the default build,
/// so an item whose ingredient list the chain data doesn't give can still take extras, and one that does can also lose pieces.
public struct BurgerEdit: Equatable, Sendable {
    public let itemName: String
    public let base: Nutrition                              // the chain's published numbers for the item
    /// Pieces in the default build (component id → count). Empty when the chain data has no ingredient list for this item.
    public let defaults: [String: Double]
    public let hasIngredientList: Bool
    public let pool: [BuilderComponent]                     // everything that can be added or removed
    public private(set) var amounts: [String: Double]

    /// Words that mean a piece can't be added on its own (a second bun) or isn't an ingredient someone orders.
    private static let notAddable = ["bun", "toast", "seasoning", "salt", "packet", "sugar", "creamer", "stevia", "napkin"]

    public init?(menu: ChainBuilderMenu, itemName: String, fallback: Nutrition? = nil) {
        let item = menu.items.first { Self.norm($0.name) == Self.norm(itemName) }
        guard let base = item?.nutrition ?? fallback else { return nil }
        let all = menu.groups.flatMap(\.components)
        var d: [String: Double] = [:]
        if let list = item?.ingredients {
            for entry in list {
                var name = entry, count = 1.0
                if let r = entry.range(of: #" x(\d+)$"#, options: .regularExpression) { count = Double(entry[r].dropFirst(2)) ?? 1; name = String(entry[..<r.lowerBound]) }
                let cands = all.filter { Self.norm($0.name).hasPrefix(Self.norm(name)) || Self.norm(name).hasPrefix(Self.norm($0.name)) }
                // two pieces can share a name (a slice and a bigger portion): prefer the one whose serving note names this item
                let first = Self.norm(itemName).split(separator: " ").first.map(String.init) ?? ""
                if let c = cands.first(where: { Self.norm($0.unit ?? "").contains(first) }) ?? cands.first { d[c.id, default: 0] += count }
            }
        }
        itemNameStore = item?.name ?? itemName
        self.itemName = itemNameStore; self.base = base; defaults = d; hasIngredientList = item?.ingredients != nil
        pool = all.filter { c in d[c.id] != nil || !Self.notAddable.contains { Self.norm(c.name).contains($0) } }
        amounts = d
    }
    private let itemNameStore: String

    public func amount(of c: BuilderComponent) -> Double { amounts[c.id] ?? 0 }
    public mutating func set(_ c: BuilderComponent, to a: Double) { amounts[c.id] = (a.isFinite && a > 0) ? min(a, 20) : nil }
    public mutating func step(_ c: BuilderComponent, by d: Int) { set(c, to: amount(of: c) + Double(d)) }

    /// The published numbers, plus or minus the difference each piece makes. Never below zero.
    public var total: Nutrition {
        var t = base
        for c in pool {
            let delta = amount(of: c) - (defaults[c.id] ?? 0)
            if delta != 0 { t = t + c.nutrition.scaled(by: delta) }
        }
        return Nutrition(kcal: max(0, t.kcal), protein: max(0, t.protein), carbs: max(0, t.carbs), fat: max(0, t.fat), fiber: max(0, t.fiber),
                         sugar: max(0, t.sugar), sodiumMg: max(0, t.sodiumMg), satFat: max(0, t.satFat), cholesterolMg: max(0, t.cholesterolMg))
    }
    /// "No pickle slices", "+ 1 bacon": what is different from the default build.
    public var changes: [String] {
        pool.compactMap { c in
            let d = amount(of: c) - (defaults[c.id] ?? 0)
            guard d != 0 else { return nil }
            let n = c.name.lowercased()
            return amount(of: c) == 0 ? "No \(n)" : d > 0 ? "+ \(d.formatted(.number.precision(.fractionLength(0...2)))) \(n)" : "Less \(n)"
        }
    }
    public var isChanged: Bool { !changes.isEmpty }

    /// Applies what a receipt asked for. Returns the mods that matched a piece of this item and the lines that didn't.
    public mutating func apply(receiptLines: [String]) -> (applied: [String], unmatched: [String]) {
        var applied: [String] = [], unmatched: [String] = []
        for mod in ReceiptMods.parse(lines: receiptLines, components: pool) {
            guard let c = mod.component else { unmatched.append(mod.line); continue }
            if mod.delta < 0 { set(c, to: 0) } else { step(c, by: 1) }
            applied.append((mod.delta < 0 ? "No " : "+ ") + c.name.lowercased())
        }
        return (applied, unmatched)
    }

    static func norm(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .split(separator: " ").joined(separator: " ")
    }
}

/// Reads the modifier lines of a receipt: "NO PICKLE", "NO ONIONS", "+ BACON", "EXTRA CHEESE", "ADD MAYO".
public enum ReceiptMods {
    public struct Mod: Equatable, Sendable { public let line: String; public let delta: Double; public let component: BuilderComponent? }

    private static let words = ["no", "without", "hold", "omit", "add", "extra", "xtra", "xtr", "plus"]
    private static let short = ["pkl": "pickle", "pckl": "pickle", "chz": "cheese", "bcn": "bacon", "ktchp": "ketchup", "ketch": "ketchup", "mstd": "mustard",
                                "mayo": "mayonnaise", "lett": "lettuce", "tom": "tomato", "onion": "onions", "oni": "onions"]

    public static func parse(lines: [String], components: [BuilderComponent]) -> [Mod] {
        var out: [Mod] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            var text = line.lowercased()
            var delta = 0.0
            if text.hasPrefix("+") { delta = 1; text.removeFirst() }
            else if let w = words.first(where: { text.hasPrefix($0 + " ") }) { delta = ["no", "without", "hold", "omit"].contains(w) ? -1 : 1; text = String(text.dropFirst(w.count)) }
            else { continue }
            let tokens = BurgerEdit.norm(text).split(separator: " ").map { t -> String in
                var t = String(t); if let s = short[t] { t = s }; if t.hasSuffix("s") && t.count > 3 { t.removeLast() }; return t }
            guard !tokens.isEmpty else { continue }
            let hit = components.first { c in
                let n = BurgerEdit.norm(c.name).split(separator: " ").map { w -> String in var w = String(w); if w.hasSuffix("s") && w.count > 3 { w.removeLast() }; return w }
                return tokens.allSatisfy { t in n.contains { $0.hasPrefix(t) || t.hasPrefix($0) && $0.count > 2 } }
            }
            out.append(Mod(line: line, delta: delta, component: hit))
        }
        return out
    }
}

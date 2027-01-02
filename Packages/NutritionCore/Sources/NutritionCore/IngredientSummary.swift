import Foundation

/// A product's label: the ingredient list, and Open Food Facts' additive codes and NOVA group when it has them.
public struct LabelDetail: Codable, Hashable, Sendable {
    public var ingredients: String?
    public var additives: [String]
    public var nova: Int?
    public init(ingredients: String? = nil, additives: [String] = [], nova: Int? = nil) {
        self.ingredients = ingredients; self.additives = additives; self.nova = nova
    }
    public var isEmpty: Bool { (ingredients ?? "").isEmpty && additives.isEmpty && nova == nil }
}

extension ScoreInput {
    /// A food as the app has it. A generic food is scored by its name; everything else needs its label.
    public init(food: FoodCandidate, label: LabelDetail?) {
        let generic = food.resolvedKind.isGeneric && food.brand.isEmpty
        self.init(name: food.name, category: food.category, per100g: food.per100g, micros: food.micros,
                  ingredients: label?.ingredients, generic: generic && (label?.ingredients ?? "").isEmpty,
                  additives: label?.additives ?? [], nova: label?.nova)
    }
}

/// "14 ingredients, 3 worth knowing": the few that matter most, then the rest with a short plain description each.
public struct IngredientSummary: Sendable, Equatable {
    public enum Tone: Sendable, Equatable { case good, caution, bad, plain }
    public struct Line: Sendable, Equatable, Identifiable {
        public var id: String { title + detail }
        public let title: String
        public let detail: String
        public let tone: Tone
        /// The ingredient-list entries behind the line (empty for a plain food or an unknown word).
        public let ids: [String]
    }
    public var total = 0
    public var worth: [Line] = []
    public var others: [Line] = []
    public var unknown: [String] = []

    public var headline: String {
        "\(total) ingredient\(total == 1 ? "" : "s"), \(worth.count) worth knowing"
    }

    /// `tags` are the person's conditions and allergies (the list's `mattersFor` names).
    public init(label text: String, tags: Set<String> = [], base: IngredientBase = .bundled) {
        let label = IngredientLabel(text)
        var leaves: [(text: String, first: Bool, minor: Bool)] = []
        func walk(_ items: [IngredientLabel.Item], top: Bool) {
            for (i, item) in items.enumerated() {
                let m = base.matches(item.text)
                // a named compound ("cheese sauce") is its parts; a named ingredient ("enriched flour (...)") also counts itself
                if item.parts.isEmpty || !m.plain.isEmpty || !m.ids.isEmpty { leaves.append((item.text, top && i == 0, item.minor)) }
                walk(item.parts, top: false)
            }
        }
        walk(label.items, top: true)
        leaves = leaves.filter { !IngredientBase.words($0.text).isEmpty }
        total = leaves.count

        var sugars: [String] = [], sugarIDs: [String] = []
        var ranked: [(rank: Int, order: Int, line: Line)] = []
        var rest: [Line] = []
        for (order, leaf) in leaves.enumerated() {
            let m = base.matches(leaf.text)
            let entries = m.ids.compactMap { base[$0] }
            let name = leaf.text.prefix(1).uppercased() + leaf.text.dropFirst()
            if let sugar = entries.first(where: { $0.category == "sugar_added" }) {
                sugars.append(leaf.text.lowercased()); sugarIDs.append(sugar.id)
                continue
            }
            // the entry that says the most about this piece. "Milk" or "oats" is only an allergen note unless it matters to you.
            let telling = entries.filter { $0.category != "allergen" || $0.mattersFor.contains(where: tags.contains) }
            guard let e = (telling.isEmpty && !m.plain.isEmpty ? [] : telling.isEmpty ? entries : telling).max(by: { $0.concern < $1.concern }) else {
                if m.plain.isEmpty { unknown.append(leaf.text); rest.append(Line(title: name, detail: "Not on our list, so we can't say.", tone: .plain, ids: [])); continue }
                let whole = m.plain.contains(where: { [.whole, .meat, .dairy, .milled].contains($0) })
                let detail = whole ? "A whole food." : m.plain.contains(.refined) ? "Refined: most of the fiber is gone." : m.plain.contains(.juice) ? "Juice: the fruit's sugar without its fiber." : "Water, seasoning or a starter culture."
                let line = Line(title: name, detail: detail, tone: whole ? .good : .plain, ids: [])
                if leaf.first && (whole || m.plain.contains(.refined)) {
                    ranked.append((rank: whole ? 60 : 35, order: order, line: Line(title: "Mostly \(leaf.text.lowercased())", detail: whole ? "It's listed first, so there's more of it than anything else. A whole food." : "It's listed first. Refined: most of the fiber is gone.", tone: whole ? .good : .caution, ids: [])))
                } else { rest.append(line) }
                continue
            }
            let forYou = e.mattersFor.first(where: tags.contains)
            let sentence = e.why.split(separator: ".").first.map { $0 + "." } ?? e.why
            var line = Line(title: e.name, detail: e.why, tone: e.concern >= .mixed ? .bad : e.concern == .weak ? .caution : .plain, ids: [e.id])
            var rank: Int?
            if forYou != nil {
                let what = forYou!.replacingOccurrences(of: "allergy_", with: "").replacingOccurrences(of: "_", with: " ")
                line = Line(title: e.name, detail: "Matters for you (\(what)). \(e.why)", tone: .bad, ids: [e.id]); rank = 0
            } else if e.concern == .strong { rank = e.id == "salt" || e.id == "soy-sauce" ? 30 : 10 }
            else if e.concern == .mixed { rank = 20 }
            else if e.concern == .weak { rank = leaf.minor ? 50 : 40 }
            if let rank { ranked.append((rank: rank, order: order, line: line)) }
            else { rest.append(Line(title: e.name, detail: sentence, tone: .plain, ids: [e.id])) }
        }
        if !sugars.isEmpty {
            let unique = sugars.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            let line = unique.count == 1
                ? Line(title: "Added sugar", detail: "Listed as \(unique[0]).", tone: .caution, ids: sugarIDs)
                : Line(title: "Added sugar under \(unique.count) names", detail: unique.joined(separator: ", ").prefix(1).uppercased() + unique.joined(separator: ", ").dropFirst() + ".", tone: .caution, ids: sugarIDs)
            ranked.append((rank: 15, order: 0, line: line))
            total -= sugars.count - 1
        }
        ranked.sort { ($0.rank, $0.order) < ($1.rank, $1.order) }
        worth = ranked.prefix(3).map(\.line)
        var seen = Set(worth.map(\.id))
        others = (ranked.dropFirst(3).map(\.line) + rest).filter { seen.insert($0.id).inserted }
    }
}

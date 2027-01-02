import Foundation

/// One entry of the reviewed ingredient list (Resources/ingredients.json, see docs/ingredients-schema.md).
public struct IngredientInfo: Codable, Sendable, Equatable, Identifiable {
    public enum Concern: String, Codable, Sendable, Comparable {
        case none, weak, mixed, strong
        private var rank: Int { switch self { case .none: 0; case .weak: 1; case .mixed: 2; case .strong: 3 } }
        public static func < (a: Concern, b: Concern) -> Bool { a.rank < b.rank }
    }
    public let id, name, category, flag, evidence: String
    public let concern: Concern
    public let byAmount: Bool?
    public let why: String
    public let aliases: [String]
    public let eNumber: String?
    public let mattersFor: [String]
    public let sources: [String]
    public let status: String?
}

/// Where an entry's claims come from.
public struct IngredientSource: Codable, Sendable, Equatable {
    public let org, title, url: String
}

/// A food word that isn't an additive: what it is decides how much it helps or hurts.
public enum PlainFoodClass: String, Sendable, CaseIterable {
    case whole, meat, dairy      // whole or minimally processed
    case milled                  // whole food ground or pressed (whole wheat flour, peanut butter): good, but not "minimal"
    case juice, refined
    case ignored                 // water, herbs, spices, cultures, salt: no food value either way
}

/// The ingredient list and the plain-food words, with whole-word longest-first matching.
public struct IngredientBase: Sendable {
    public let ingredients: [IngredientInfo]
    public private(set) var sources: [String: IngredientSource] = [:]
    private let byID: [String: Int]
    private let aliases: [String: String]            // normalised alias -> ingredient id
    private let plain: [String: PlainFoodClass]
    private let longest: Int                         // words in the longest alias

    public static let bundled: IngredientBase = {
        struct File: Decodable { let ingredients: [IngredientInfo]; let sources: [String: IngredientSource] }
        func data(_ name: String) -> Data? { Bundle.module.url(forResource: name, withExtension: "json").flatMap { try? Data(contentsOf: $0) } }
        let file = data("ingredients").flatMap { try? JSONDecoder().decode(File.self, from: $0) }
        let words = data("plain-foods").flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
        return IngredientBase(ingredients: file?.ingredients ?? [], plain: words, sources: file?.sources ?? [:])
    }()

    public init(ingredients: [IngredientInfo], plain words: [String: [String]], sources: [String: IngredientSource] = [:]) {
        self.ingredients = ingredients; self.sources = sources
        var ids: [String: Int] = [:], names: [String: String] = [:], plain: [String: PlainFoodClass] = [:], longest = 1
        for (i, e) in ingredients.enumerated() {
            ids[e.id] = i
            for a in e.aliases {
                let t = Self.words(a)
                if !t.isEmpty { names[t.joined(separator: " ")] = e.id; longest = max(longest, t.count) }
            }
        }
        for (key, list) in words {
            guard let c = PlainFoodClass(rawValue: key) else { continue }
            for w in list {
                let t = Self.words(w)
                if !t.isEmpty { plain[t.joined(separator: " ")] = c; longest = max(longest, t.count) }
            }
        }
        byID = ids; aliases = names; self.plain = plain; self.longest = longest
    }

    /// Entries whose name or label spellings contain the typed words, names that start with them first.
    public func search(_ text: String) -> [IngredientInfo] {
        let q = text.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return ingredients.filter { $0.name.lowercased().contains(q) || $0.aliases.contains { $0.contains(q) } }
            .sorted { ($0.name.lowercased().hasPrefix(q) ? 0 : 1, $0.name) < ($1.name.lowercased().hasPrefix(q) ? 0 : 1, $1.name) }
    }

    public subscript(id: String) -> IngredientInfo? { byID[id].map { ingredients[$0] } }

    /// The normalisation in docs/ingredients-schema.md, split into words.
    static func words(_ label: String) -> [String] {
        var s = label.lowercased().replacingOccurrences(of: "’", with: "'")
        s = s.replacingOccurrences(of: "[^a-z0-9&#'.\\-/ ]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\be[ \\-]+([0-9]{3,4}[a-z]?)\\b", with: "e$1", options: .regularExpression)
        return s.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".'-/")) }.filter { !$0.isEmpty }
    }

    /// What one piece of a label names: additive-list entries and plain-food classes, longest match first, never overlapping
    /// within each of the two lists.
    public func matches(_ text: String) -> (ids: [String], plain: [PlainFoodClass]) {
        let t = Self.words(text)
        var ids: [String] = [], classes: [PlainFoodClass] = []
        func scan<V>(_ table: [String: V], _ found: (V) -> Void) {
            var i = 0
            while i < t.count {
                var step = 1
                var n = min(longest, t.count - i)
                while n > 0 {
                    if let v = table[t[i..<(i + n)].joined(separator: " ")] { found(v); step = n; break }
                    n -= 1
                }
                i += step
            }
        }
        scan(aliases) { ids.append($0) }
        scan(plain) { classes.append($0) }
        return (ids, classes)
    }
}

/// A label's ingredient list as a tree: "cheese sauce (whey, salt), water" keeps whey and salt inside the sauce.
public struct IngredientLabel: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        public var text: String
        public var parts: [Item] = []
        /// Listed under "2% or less" (or similar): very little of it.
        public var minor = false
    }
    public var items: [Item] = []
    /// "Contains: milk, soy" at the end, and "may contain ..." (shared equipment and the like).
    public var contains = "", mayContain = ""

    public init(_ label: String) {
        var s = label.replacingOccurrences(of: "\n", with: " ")
        s = s.replacingOccurrences(of: "(?i)^\\s*ingredients?\\s*:", with: "", options: .regularExpression)
        // the allergen statements come off the end first: they are not ingredients
        func cut(_ pattern: String) -> String {
            guard let r = s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return "" }
            let tail = String(s[r.lowerBound...]); s.removeSubrange(r.lowerBound...); return tail
        }
        mayContain = cut("(may contain|(manufactured|produced|made|processed|packed) (in|on) (a |shared )?(facility|equipment|lines?))\\b")
        contains = cut("(allergens?\\s*:|\\bcontains\\s*:|\\.\\s*contains\\s+(?!(less|\\d|no more|one or more)))")
        // "contains 2% or less of: a, b" marks everything after it as minor
        // only with "contains", "less than" or "or less" around it, so "2% milk" stays an ingredient
        s = s.replacingOccurrences(of: "(?i)(and )?((contains:? )?(less than|no more than) ?[0-9.]+ ?%|contains:? ?[0-9.]+ ?%|[0-9.]+ ?% or less)( or less)? ?(of\\b ?)?(each\\b ?)?(of\\b ?)?(the following\\b ?)?:?",
                                   with: ",\u{1}", options: .regularExpression)
        var minor = false
        items = Self.parse(Array(s), minor: &minor)
    }

    private static func parse(_ chars: [Character], minor: inout Bool) -> [Item] {
        var out: [Item] = [], name = "", parts: [Item] = []
        var i = 0
        func push() {
            let text = name.trimmingCharacters(in: CharacterSet(charactersIn: " .:*"))
            if !text.isEmpty || !parts.isEmpty { out.append(Item(text: text, parts: parts, minor: minor)) }
            name = ""; parts = []
        }
        while i < chars.count {
            switch chars[i] {
            case ",", ";": push()
            case "\u{1}": push(); minor = true
            case "(", "[", "{":
                var depth = 1, j = i + 1
                while j < chars.count {
                    if "([{".contains(chars[j]) { depth += 1 } else if ")]}".contains(chars[j]) { depth -= 1; if depth == 0 { break } }
                    j += 1
                }
                var inner = minor
                parts += parse(Array(chars[(i + 1)..<min(j, chars.count)]), minor: &inner)
                i = j
            case ")", "]", "}": break
            default: name.append(chars[i])
            }
            i += 1
        }
        push()
        return out
    }

    /// Every piece of text in the list, in order, at any depth.
    public var allTexts: [String] {
        func walk(_ list: [Item]) -> [String] { list.flatMap { [$0.text] + walk($0.parts) } }
        return walk(items)
    }
}

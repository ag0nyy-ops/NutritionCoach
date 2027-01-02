import Foundation

/// The logic behind the visual chain builder: a chain's components grouped by step, a build as amounts per component, and the running total.
/// Amount 1 is "regular". Meats and cheeses start there. Subs and bowls take more than one meat, subs more than one cheese.

public struct BuilderComponent: Hashable, Identifiable, Sendable {
    public var id: String { group + "/" + name + "/" + (unit ?? "") }   // two pieces can share a name (a slice and a double portion)
    public let name: String, group: String
    public let unit: String?              // the chain's own serving words ("4 oz", "2 strips"), shown beside the amount
    public let nutrition: Nutrition       // for one regular amount
    /// What the chain also publishes, keyed by `Nutrient.rawValue`, in that nutrient's unit: added sugar, and vitamin A, vitamin C, calcium and iron
    /// (the chain gives % Daily Value; converted with the FDA's Daily Values). Missing stays missing, never a guess.
    public let micros: [String: Double]
}

public struct BuilderGroup: Hashable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let components: [BuilderComponent]
    /// Bread, tortilla and other bases take one choice; every other group takes several.
    public var allowsMultiple: Bool { !BuilderGroup.singleChoice.contains(name.lowercased()) }
    static let singleChoice: Set<String> = ["breads", "base"]
}

/// A published menu item (a whole sandwich or bowl), with the chain's own numbers.
public struct BuilderItem: Hashable, Sendable {
    public let name: String, section: String
    public let nutrition: Nutrition
    /// The item's ingredient list when the chain data has one: component names, with a count ("... x2").
    public let ingredients: [String]?
}

public struct ChainBuilderMenu: Sendable {
    public let chain: String
    public let groups: [BuilderGroup]
    public let items: [BuilderItem]

    /// Reads a `data/chains/<chain>.json` file. Only component rows are used. A missing number counts as zero, never a guess.
    public init(json: Data) throws {
        struct File: Decodable { let chain: String; let rows: [Row]; let ordering_model: Model?
            struct Model: Decodable { let ingredient_lists: [String: [String]]? } }
        struct Row: Decodable { let section: String; let name: String; let kind: String; let serving: String?; let nutrients: [String: Num?] }
        /// A number, or text like "<1" or "105-169" that the chain printed instead. Text counts as zero, never a guess.
        struct Num: Decodable { let v: Double; init(from d: Decoder) throws { let c = try d.singleValueContainer(); v = (try? c.decode(Double.self)) ?? 0 } }
        let f = try JSONDecoder().decode(File.self, from: json)
        var order: [String] = [], by: [String: [BuilderComponent]] = [:], items: [BuilderItem] = []
        func nutrition(_ r: Row) -> Nutrition {
            func v(_ k: String) -> Double { (r.nutrients[k] ?? nil)?.v ?? 0 }
            return Nutrition(kcal: v("cal"), protein: v("protein_g"), carbs: v("carb_g"), fat: v("fat_g"), fiber: v("fiber_g"),
                             sugar: v("sugar_g"), sodiumMg: v("sodium_mg"), satFat: v("sat_fat_g"), cholesterolMg: v("chol_mg"))
        }
        for r in f.rows where r.kind == "item" {
            items.append(BuilderItem(name: r.name, section: r.section, nutrition: nutrition(r), ingredients: f.ordering_model?.ingredient_lists?[r.name]))
        }
        for r in f.rows where r.kind == "component" {
            func v(_ k: String) -> Double { (r.nutrients[k] ?? nil)?.v ?? 0 }
            let n = Nutrition(kcal: v("cal"), protein: v("protein_g"), carbs: v("carb_g"), fat: v("fat_g"), fiber: v("fiber_g"),
                              sugar: v("sugar_g"), sodiumMg: v("sodium_mg"), satFat: v("sat_fat_g"), cholesterolMg: v("chol_mg"))
            func has(_ k: String) -> Bool { (r.nutrients[k] ?? nil) != nil }
            var m: [String: Double] = [:]
            if has("added_sugar_g") { m[Nutrient.addedSugar.rawValue] = v("added_sugar_g") }
            if has("vit_a_dv_pct") { m[Nutrient.vitaminA.rawValue] = v("vit_a_dv_pct") * 9 }          // DV 900 mcg RAE
            if has("vit_c_dv_pct") { m[Nutrient.vitaminC.rawValue] = v("vit_c_dv_pct") * 0.9 }        // DV 90 mg
            if has("calcium_dv_pct") { m[Nutrient.calcium.rawValue] = v("calcium_dv_pct") * 13 }      // DV 1,300 mg
            if has("iron_dv_pct") { m[Nutrient.iron.rawValue] = v("iron_dv_pct") * 0.18 }             // DV 18 mg
            if by[r.section] == nil { order.append(r.section) }
            by[r.section, default: []].append(BuilderComponent(name: r.name, group: r.section, unit: r.serving, nutrition: n, micros: m))
        }
        chain = f.chain; self.items = items
        groups = order.map { BuilderGroup(name: $0, components: by[$0]!) }
    }
}

public struct BuilderState: Equatable, Sendable {
    public private(set) var amounts: [String: Double] = [:]     // component id -> multiples of regular
    /// A Subway footlong is two 6-inch servings; everything else is 1.
    public var sizeFactor = 1.0
    public init() {}

    public func amount(of c: BuilderComponent) -> Double { amounts[c.id] ?? 0 }

    /// Adds at regular. In a single-choice group it replaces the current pick. Adding what is already there changes nothing.
    public mutating func add(_ c: BuilderComponent, in group: BuilderGroup) {
        guard amounts[c.id] == nil else { return }
        if !group.allowsMultiple { for o in group.components { amounts[o.id] = nil } }
        amounts[c.id] = 1
    }

    /// + and −: whole steps on that one number, nothing else moves. Going to zero removes the component.
    public mutating func step(_ c: BuilderComponent, by delta: Int) { set(c, to: (amounts[c.id] ?? 0) + Double(delta)) }

    /// A typed amount. Zero or less removes. Capped so a typo can't log a thousand servings.
    public mutating func set(_ c: BuilderComponent, to a: Double) {
        guard a.isFinite, a > 0 else { amounts[c.id] = nil; return }
        amounts[c.id] = min(a, 20)
    }

    /// The text field's contents: "2", "1.5" or "1,5". Nil when it isn't a number, so return can leave the old value alone.
    public static func parseAmount(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    /// The listed micronutrients and added sugar of the build. Only what the chain publishes; a nutrient no picked piece lists is absent.
    public func micros(in menu: ChainBuilderMenu) -> NutrientAmounts {
        var t: NutrientAmounts = [:]
        for g in menu.groups { for c in g.components { if let a = amounts[c.id] { for (k, v) in c.micros { t[k, default: 0] += v * a * sizeFactor } } } }
        return t
    }

    public func total(in menu: ChainBuilderMenu) -> Nutrition {
        var t = Nutrition()
        for g in menu.groups { for c in g.components { if let a = amounts[c.id] { t = t + c.nutrition.scaled(by: a * sizeFactor) } } }
        return t
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// One food the bar read out of the line, with the database matches it is choosing between.
struct CommandDraft: Identifiable {
    let id = UUID()
    var item: ParsedFoodItem
    /// Ranked matches, best first (your foods, then the on-device index, then Open Food Facts and USDA).
    var options: [FoodCandidate] = []
    var pick = 0
    var included = true
    var searching = true
    var grams = 0.0
    /// The weight is a guess (a cup of something with no known density, a count with no serving).
    var estimated = false
    var prep = FoodState.none

    var match: FoodCandidate? { options.indices.contains(pick) ? options[pick] : nil }
    var ready: Bool { included && match != nil && grams > 0 }

    var nutrition: Nutrition {
        guard let c = match else { return Nutrition() }
        return Cooking.per100g(c.per100g, from: c.state, to: c.canSwitchPrep ? prep : .none, yield: c.cookedYield).forGrams(grams)
    }

    /// "2 · 100 g", "1.5 cups · 278 g est."
    var amountText: String {
        let q = NumFmt.amount(item.quantity)
        let unit = item.unit.map { " \(Self.unitName($0, plural: item.quantity != 1))" } ?? ""
        return "\(q)\(unit) · \(NumFmt.int(grams)) g\(estimated ? " est." : "")"
    }

    static func unitName(_ u: DescribedUnit, plural: Bool) -> String {
        switch u {
        case .gram: "g"; case .ounce: "oz"; case .pound: "lb"; case .milliliter: "ml"; case .fluidOunce: "fl oz"
        case .tablespoon: "tbsp"; case .teaspoon: "tsp"
        case .cup: plural ? "cups" : "cup"; case .slice: plural ? "slices" : "slice"
        case .piece: plural ? "pieces" : "piece"; case .serving: plural ? "servings" : "serving"
        }
    }

    /// Picks a match and works out its grams again (a different food can have a different serving).
    mutating func choose(_ i: Int) {
        guard options.indices.contains(i) else { return }
        pick = i
        resolve()
    }

    mutating func resolve() {
        guard let c = match else { grams = 0; estimated = false; return }
        let r = DescribeResolver.grams(for: item, matched: c)
        grams = r.grams; estimated = r.estimated
        let words = Set(FoodText.words(item.query))
        let wantsCooked = !words.isDisjoint(with: ["cooked", "grilled", "roasted", "boiled", "baked"])
        prep = c.canSwitchPrep ? (wantsCooked ? .cooked : c.state) : .none
    }
}

/// The command bar's state: the typed line, what it parsed into, and the matches. Logging goes through `FoodRepository` like everywhere else.
@MainActor @Observable final class CommandBarModel {
    var text = ""
    private(set) var drafts: [CommandDraft] = []
    private(set) var quickAdd: Nutrition?
    private(set) var mealHint: Meal?
    /// What the last log put on the day, for the inline Undo.
    private(set) var lastLogged: [LogEntry] = []
    private(set) var lastLoggedSummary: String?
    /// Goes up once per log (drives the success haptic; Undo doesn't fire it).
    private(set) var logCount = 0
    /// The text the drafts were made from.
    private(set) var parsedText = ""

    /// The drafts describe what is in the bar now and every match has landed.
    var settled: Bool { parsedText == text && !stillSearching }

    var hasLine: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }
    var readyCount: Int { drafts.filter(\.ready).count + (quickAdd == nil ? 0 : 1) }
    var stillSearching: Bool { drafts.contains { $0.searching } }
    var readyTotal: Nutrition { drafts.filter(\.ready).reduce(quickAdd ?? Nutrition()) { $0 + $1.nutrition } }

    /// Runs from `.task(id: text)`, so each keystroke cancels the last one.
    func refresh(library: [FoodCandidate]) async {
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }
        let typed = text
        let line = CommandBarParser.parse(typed)
        quickAdd = line.quickAdd
        mealHint = line.meal.flatMap(Meal.init(rawValue:))

        // keep the drafts (and the matches you picked) for foods that are still in the line; only new foods are searched
        var next: [CommandDraft] = []
        var old = drafts
        for item in line.items {
            if let i = old.firstIndex(where: { $0.item.query == item.query }) {
                var d = old.remove(at: i)
                if d.item != item { d.item = item; d.resolve() }
                next.append(d)
            } else {
                next.append(CommandDraft(item: item))
            }
        }
        drafts = next
        parsedText = typed

        for d in next where d.searching {
            let options = await Self.matches(for: d.item, library: library)
            guard !Task.isCancelled else { return }
            guard let i = drafts.firstIndex(where: { $0.id == d.id }) else { continue }
            drafts[i].options = options
            drafts[i].searching = false
            drafts[i].pick = 0
            drafts[i].included = !options.isEmpty
            drafts[i].resolve()
        }
    }

    func choose(_ option: Int, for id: CommandDraft.ID) {
        guard let i = drafts.firstIndex(where: { $0.id == id }) else { return }
        drafts[i].choose(option)
        drafts[i].included = true
    }

    func toggle(_ id: CommandDraft.ID) {
        guard let i = drafts.firstIndex(where: { $0.id == id }), drafts[i].match != nil else { return }
        drafts[i].included.toggle()
    }

    func clear() { text = ""; drafts = []; quickAdd = nil; mealHint = nil; parsedText = "" }

    /// Logs every ready line item to `day`. Returns how many entries it made.
    @discardableResult
    func commit(meal: Meal, day: Date, context: ModelContext) -> Int {
        var made: [LogEntry] = []
        for d in drafts where d.ready {
            guard let c = d.match else { continue }
            let food = FoodRepository.upsert(c, context: context)
            let portion = Self.portion(for: d, food: food)
            made.append(FoodRepository.log(food: food, grams: d.grams, servings: portion.unit == .servings ? portion.amount : nil,
                                           prep: food.canSwitchPrep ? d.prep : .none, unit: portion.unit, amount: portion.amount,
                                           meal: meal, day: day, context: context))
        }
        if let q = quickAdd { made.append(FoodRepository.quickAdd(q, meal: meal, day: day, context: context)) }
        guard !made.isEmpty else { return 0 }
        lastLogged = made; logCount += 1
        let kcal = made.reduce(0) { $0 + $1.nutrition.kcal }
        lastLoggedSummary = "\(made.count == 1 ? made[0].displayName : "\(made.count) items") · \(NumFmt.grouped(kcal)) kcal to \(meal.name)"
        clear()
        return made.count
    }

    /// One tap from the recents strip: the amount you used last time.
    func logAgain(_ food: FoodItem, meal: Meal, day: Date, context: ModelContext) {
        let e = FoodRepository.logAgain(food, meal: meal, day: day, context: context)
        lastLogged = [e]; logCount += 1
        lastLoggedSummary = "\(food.name) · \(NumFmt.grouped(e.nutrition.kcal)) kcal to \(meal.name)"
    }

    func undoLast(context: ModelContext) {
        for e in lastLogged { FoodRepository.removeFromHealth(e); context.delete(e) }
        try? context.save()
        lastLogged = []; lastLoggedSummary = nil
    }

    func dismissLogged() { lastLogged = []; lastLoggedSummary = nil }

    // MARK: matching

    /// This iPhone first (your foods and the bundled index); the network only when nothing you've eaten before matches.
    static func matches(for item: ParsedFoodItem, library: [FoodCandidate]) async -> [FoodCandidate] {
        var pool = await FoodSearchHub.shared.foods(for: item.query, library: library, online: false)
        if pool.first.map({ $0.useCount > 0 || $0.isFavorite }) != true, pool.count < 3 {
            pool = await FoodSearchHub.shared.foods(for: item.query, library: library)
        }
        return Array(preferPrep(pool, for: item.query).prefix(8))
    }

    /// "grilled chicken" wants the cooked entry, plain meat the raw one.
    private static func preferPrep(_ pool: [FoodCandidate], for query: String) -> [FoodCandidate] {
        let words = Set(FoodText.words(query))
        let wantsCooked = !words.isDisjoint(with: ["cooked", "grilled", "roasted", "boiled", "baked"])
        let wantsRaw = words.contains("raw") || (!wantsCooked && Cooking.defaultsToRaw(query))
        guard wantsCooked || wantsRaw else { return pool }
        let want: FoodState = wantsCooked ? .cooked : .raw
        // never jump over a food you have logged before
        guard pool.first.map({ $0.useCount == 0 && !$0.isFavorite }) ?? false,
              let i = pool.prefix(6).firstIndex(where: { $0.state == want }), i > 0 else { return pool }
        var p = pool; let c = p.remove(at: i); p.insert(c, at: 0); return p
    }

    /// How the entry remembers its amount: a weight for a weight, otherwise the food's own serving when it has one.
    static func portion(for d: CommandDraft, food: FoodItem) -> Portion {
        switch d.item.unit {
        case .gram?, .pound?: return Portion(.grams, d.grams)
        case .ounce?: return Portion(.ounces, d.item.quantity)
        default:
            let s = Serving(label: food.servingLabel, grams: food.servingGrams)
            if !s.isPer100g, food.servingGrams > 0 { return Portion(.servings, d.grams / food.servingGrams) }
            return Portion(.grams, d.grams)
        }
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Which chains have a build-your-own screen: the ones whose component data ships in the app (`data/chains/<name>.json`).
enum ChainMenuStore {
    /// Chains with a build-your-own screen (Places → chain → Build your own).
    private static let builders = ["subway": "subway", "chipotle": "chipotle"]
    static let builderPlaces = ["Subway", "Chipotle"]
    /// Chains whose burgers can be edited from the item page.
    private static let burgers = ["mcdonald": "mcdonalds", "in-n-out": "innout", "whataburger": "whataburger"]

    private static func load(_ file: String) -> ChainBuilderMenu? {
        guard let url = Bundle.main.url(forResource: file, withExtension: "json", subdirectory: "chains"), let data = try? Data(contentsOf: url) else { return nil }
        return try? ChainBuilderMenu(json: data)
    }
    /// Every chain in the bundled data: its file name and the chain's own name. Read once.
    static let chains: [(file: String, name: String)] = {
        let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "chains") ?? []
        struct Name: Decodable { let chain: String }
        return urls.compactMap { u in
            (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(Name.self, from: $0) }.map { (u.deletingPathExtension().lastPathComponent, $0.chain) }
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }()
    static func menu(file: String) -> ChainBuilderMenu? { load(file) }
    /// Chains that have a build-your-own screen.
    static let builderFiles: Set<String> = Set(builders.values)
    static func menu(for place: String) -> ChainBuilderMenu? {
        builders.first { place.lowercased().contains($0.key) }.flatMap { load($0.value) }
    }
    /// The chain's data for editing one of its burgers, when the item is a burger and the chain data has pieces to edit.
    static func burgerMenu(brand: String, itemName: String) -> ChainBuilderMenu? {
        let n = itemName.lowercased()
        guard ["burger", "whopper", "pounder", "mcdouble", "big mac", "double-double", "hamburger", "daily double"].contains(where: n.contains) else { return nil }
        return burgers.first { brand.lowercased().contains($0.key) }.flatMap { load($0.value) }
    }
}

// MARK: what a chain's screen is made of

/// One big marker tile: which groups it covers and how it looks.
private struct BuildStep: Identifiable {
    let id: String, title: String, emoji: String, strip: Color, groups: [String]
}
/// The segmented choice at the top: the container the pieces go in.
private struct ItemType: Hashable {
    enum Shape { case bowl, tortilla, salad, roll }
    let name: String, shape: Shape, baseName: String?, size: Double
}
private struct ChainLayout {
    let steps: [BuildStep], types: [ItemType]
    static func of(_ chain: String) -> ChainLayout {
        if chain.lowercased().contains("subway") {
            return .init(steps: [
                .init(id: "bread", title: "bread", emoji: "🥖", strip: Color(red: 0.80, green: 0.62, blue: 0.36), groups: ["breads"]),
                .init(id: "meat", title: "meat", emoji: "🥓", strip: Color(red: 0.80, green: 0.42, blue: 0.22), groups: ["proteins"]),
                .init(id: "cheese", title: "cheese", emoji: "🧀", strip: Color(red: 0.93, green: 0.74, blue: 0.20), groups: ["cheese"]),
                .init(id: "other", title: "other", emoji: "🥬", strip: Color(red: 0.36, green: 0.66, blue: 0.34), groups: ["vegetables", "condiments", "seasonings"])],
                types: [.init(name: "6-inch", shape: .roll, baseName: nil, size: 1), .init(name: "Footlong", shape: .roll, baseName: nil, size: 2)])
        }
        return .init(steps: [
            .init(id: "meat", title: "meat", emoji: "🍗", strip: Color(red: 0.80, green: 0.42, blue: 0.22), groups: ["protein"]),
            .init(id: "rice", title: "rice", emoji: "🍚", strip: Color(red: 0.80, green: 0.68, blue: 0.48), groups: ["rice"]),
            .init(id: "beans", title: "beans", emoji: "🫘", strip: Color(red: 0.55, green: 0.38, blue: 0.68), groups: ["beans"]),
            .init(id: "other", title: "other", emoji: "🥗", strip: Color(red: 0.36, green: 0.66, blue: 0.34), groups: ["salsa", "toppings"])],
            types: [.init(name: "Bowl", shape: .bowl, baseName: nil, size: 1),
                    .init(name: "Burrito", shape: .tortilla, baseName: "Flour Tortilla (burrito)", size: 1),
                    .init(name: "Salad", shape: .salad, baseName: "Supergreens Salad Mix", size: 1)])
    }
}

private extension BuilderComponent {
    var isContainerPiece: Bool { ["base", "breads"].contains(group.lowercased()) }
    /// "Cilantro-Lime White Rice" reads as "White rice" on a small label.
    var shortName: String {
        var n = name.replacingOccurrences(of: "Cilantro-Lime ", with: "").replacingOccurrences(of: " (entree)", with: "")
            .replacingOccurrences(of: " (topping/side)", with: "").replacingOccurrences(of: "6in ", with: "")
        if let r = n.range(of: " (") { n = String(n[..<r.lowerBound]) }
        return n
    }
}

// MARK: the screen

struct ChainBuilderView: View {
    let menu: ChainBuilderMenu
    let meal: Meal
    let day: Date
    /// Opened from "Generate meal": make a build as soon as the screen appears, and call `onDone` instead of just going back after logging.
    var autoGenerate = false
    var onDone: (() -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @State private var state = BuilderState()
    @State private var typeIndex = 0
    @State private var openStep: String?
    @State private var editing: String?
    @State private var seed: UInt64 = 0
    @State private var generatedFrom: BuilderState?
    @State private var noRoom = false
    @State private var saved = false

    private var layout: ChainLayout { .of(menu.chain) }
    private var type: ItemType { layout.types[min(typeIndex, layout.types.count - 1)] }
    private var total: Nutrition { state.total(in: menu) }
    private func group(_ name: String) -> BuilderGroup? { menu.groups.first { $0.name.lowercased() == name } }
    private func component(_ id: String) -> BuilderComponent? { menu.groups.flatMap(\.components).first { $0.id == id } }
    private var picked: [BuilderComponent] { menu.groups.flatMap(\.components).filter { state.amount(of: $0) > 0 } }

    /// Today's logged nutrient amounts (sodium, saturated fat, vitamins and so on), summed from what is already in the log.
    private var todayPanel: (values: NutrientAmounts, partial: Set<String>) {
        let cal = Calendar.current
        let sum = NutrientMath.sum(entries.filter { cal.isDate($0.timestamp, inSameDayAs: day) }.map(\.panel))
        return (sum.values, sum.partial)
    }
    /// The build as nutrient amounts, in the same keys the log uses.
    private var buildAmounts: NutrientAmounts { Self.amounts(of: total, micros: state.micros(in: menu)) }
    static func amounts(of n: Nutrition, micros: NutrientAmounts) -> NutrientAmounts {
        var m = micros
        for (k, v) in [("sodium", n.sodiumMg), ("saturatedFat", n.satFat), ("cholesterol", n.cholesterolMg), ("fiber", n.fiber), ("sugar", n.sugar)] where v > 0 { m[k] = v }
        return m
    }

    /// The day's budget for this meal, from today's target, what is already logged and how much room is left under each nutrient ceiling.
    /// Nil with no target set.
    private var budget: MealBudget? {
        guard let t = targets.baseTarget(on: day), t.kcal > 0 else { return nil }
        let cal = Calendar.current
        let eaten = entries.filter { cal.isDate($0.timestamp, inSameDayAs: day) }.map(\.nutrition)
        let idx = Meal.allCases.firstIndex(of: meal) ?? 0
        let held = (idx + 1 ..< Meal.allCases.count).reduce(0.0) { $0 + MealBudget.defaultShare($1) } * t.kcal
        var b = MealBudget(targetKcal: t.kcal, eatenKcal: eaten.reduce(0) { $0 + $1.kcal }, heldBackKcal: held,
                           proteinTarget: t.protein > 0 ? t.protein : nil, eatenProtein: eaten.reduce(0) { $0 + $1.protein })
        b.headroom = LimitWatch.headroom(amounts: todayPanel.values, targets: NutrientTargetStore.targets(), age: EnergyProfile.load()?.age(on: .now))
        return b
    }
    /// The nutrient this build pushes closest to (or past) its ceiling for the day, when that is 80% or more.
    private var limitNote: LimitStatus? {
        guard !state.amounts.isEmpty else { return nil }
        var all = todayPanel.values
        for (k, v) in buildAmounts { all[k, default: 0] += v }
        return LimitWatch.statuses(amounts: all, partial: todayPanel.partial, targets: NutrientTargetStore.targets(), age: EnergyProfile.load()?.age(on: .now)).first { $0.level >= .close }
    }
    private var fitIt: FitSuggestion? { budget.flatMap { MealGenerator.fitSuggestion(menu: menu, state: state, budget: $0) } }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.cardGap) {
                BuildTotalCard(total: total, fitIt: fitIt, apply: applyFit)
                if layout.types.count > 1 {
                    Picker("Type", selection: $typeIndex) { ForEach(layout.types.indices, id: \.self) { Text(layout.types[$0].name).tag($0) } }.pickerStyle(.segmented)
                }
                HStack(spacing: 8) { ForEach(layout.steps) { st in StepTile(step: st, subtitle: subtitle(st)) { openStep = st.id } } }
                BuildArt(menu: menu, state: state, shape: type.shape, animated: !reduceMotion) { editing = $0.id }
                    .frame(height: 310)
            }
            .padding(.horizontal).padding(.bottom, 16)
        }
        .healthPage()
        .navigationTitle("\(menu.chain), CUSTOM").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onAppear { applyType(); if autoGenerate && state.amounts.count <= 1 && generatedFrom == nil { generate() } }
        .onChange(of: typeIndex) { _, _ in applyType() }
        .sheet(item: Binding(get: { openStep.map { StepRef(id: $0) } }, set: { openStep = $0?.id })) { ref in
            if let st = layout.steps.first(where: { $0.id == ref.id }) { PickerSheet(step: st, groups: st.groups.compactMap(group), state: $state) }
        }
        .sheet(item: Binding(get: { editing.map { StepRef(id: $0) } }, set: { editing = $0?.id })) { ref in
            if let c = component(ref.id) { AmountSheet(component: c, state: $state) }
        }
        .sensoryFeedback(.success, trigger: saved)
    }

    private struct StepRef: Identifiable { let id: String }

    private func subtitle(_ st: BuildStep) -> String? {
        let p = picked.filter { st.groups.contains($0.group.lowercased()) }
        return p.isEmpty ? nil : p.count == 1 ? p[0].shortName : "\(p.count) picked"
    }

    /// The segmented type sets the size and, for a burrito or salad, the tortilla or greens the pieces sit in.
    private func applyType() {
        state.sizeFactor = type.size
        guard let base = group("base") else { return }
        for c in base.components { state.set(c, to: 0) }
        if let n = type.baseName, let c = base.components.first(where: { $0.name == n }) { state.add(c, in: base) }
    }

    private func applyFit() {
        guard let f = fitIt else { return }
        switch f.kind { case .drop: state.set(f.component, to: 0); case .lighter(_, let b): state.set(f.component, to: b) }
    }

    private func generate() {
        guard let b = budget else { return }
        seed &+= 1
        var start = BuilderState(); start.sizeFactor = type.size
        if let base = group("base"), let n = type.baseName, let c = base.components.first(where: { $0.name == n }) { start.add(c, in: base) }
        if let s = MealGenerator.generate(menu: menu, from: start, budget: b, seed: seed) { state = s; generatedFrom = s; noRoom = false }
        else { noRoom = true; generatedFrom = nil }
    }

    // MARK: bottom: status pill, then Generate and Log side by side

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let n = limitNote {
                pill("\(n.limit.nutrient.displayName) \(n.level == .over ? "over" : "close to") today's limit with this: \(Int((n.fraction * 100).rounded()))%", symbol: "exclamationmark.triangle.fill", tint: n.level == .over ? Theme.Palette.recoveryLow : Theme.Palette.recoveryStrained)
            }
            if let b = budget, let g = generatedFrom, g == state {
                pill("Fits today: leaves \(Int(b.leftAfter(total.kcal).rounded())) kcal for later", symbol: "checkmark.circle.fill", tint: Theme.Palette.calories)
            } else if noRoom {
                pill("Not enough room left today for a full meal here", symbol: "exclamationmark.circle", tint: Theme.Palette.caloriesOver)
            } else if budget == nil {
                pill("Set a calorie target to generate a meal", symbol: "info.circle", tint: .secondary)
            }
            HStack(spacing: 10) {
                Button(action: generate) {
                    Label(generatedFrom == nil ? "Generate for me" : "Try another", systemImage: "sparkles").frame(maxWidth: .infinity).font(.headline)
                        .padding(.vertical, 14).foregroundStyle(.white)
                        .background(Color(red: 0.07, green: 0.30, blue: 0.15), in: Theme.Shapes.control)
                }
                .buttonStyle(.plain).disabled(budget == nil)
                Button { log() } label: {
                    Text("Log \(Int(total.kcal.rounded())) kcal").frame(maxWidth: .infinity)
                }
                .buttonStyle(.healthPrimary).disabled(state.amounts.isEmpty)
            }
        }
        .padding(.horizontal).padding(.vertical, 10).background(.bar)
    }

    /// Logs the build as one entry with its calories and macros, plus every nutrient the chain lists, so the day's limits see it.
    private func log() {
        let e = FoodRepository.quickAdd(total, meal: meal, day: day, context: context)
        e.extras = buildAmounts
        try? context.save()
        saved.toggle(); (onDone ?? dismiss.callAsFunction)()
    }

    private func pill(_ text: String, symbol: String, tint: Color) -> some View {
        Label(text, systemImage: symbol).font(.footnote.weight(.semibold)).foregroundStyle(tint)
            .padding(.horizontal, 12).padding(.vertical, 6).background(tint.opacity(0.15), in: Capsule())
    }
}

// MARK: summary card

private struct BuildTotalCard: View {
    let total: Nutrition
    let fitIt: FitSuggestion?
    let apply: () -> Void

    var body: some View {
        let p = total.protein * 4, c = total.carbs * 4, f = total.fat * 9, sum = max(p + c + f, 1)
        VStack(alignment: .leading, spacing: 10) {
            Text("\(Text("\(Int(total.kcal.rounded()))").font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()) \(Text("kcal").font(.title3).foregroundStyle(.secondary))")
            HStack(spacing: 14) {
                macro("P", total.protein, Theme.Palette.protein); macro("C", total.carbs, Theme.Palette.carbs); macro("F", total.fat, Theme.Palette.fat)
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    Capsule().fill(Theme.Palette.protein).frame(width: max(0, g.size.width * p / sum))
                    Capsule().fill(Theme.Palette.carbs).frame(width: max(0, g.size.width * c / sum))
                    Capsule().fill(Theme.Palette.fat).frame(width: max(0, g.size.width * f / sum))
                }
            }
            .frame(height: 6).background(Capsule().fill(Color(.tertiarySystemFill)))
            Text(total.kcal > 0 ? "\(Int((p / sum * 100).rounded()))% protein · \(Int((c / sum * 100).rounded()))% carbs · \(Int((f / sum * 100).rounded()))% fat" : "Nothing picked yet")
                .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            if let fit = fitIt {
                Button(action: apply) {
                    Label("Fit it: \(fit.text)", systemImage: "wand.and.stars").font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Theme.Palette.caloriesOver.opacity(0.15), in: Capsule())
                        .foregroundStyle(Theme.Palette.caloriesOver)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).healthCard()
        .accessibilityElement(children: .combine)
    }

    private func macro(_ l: String, _ g: Double, _ tint: Color) -> some View {
        HStack(spacing: 5) { Circle().fill(tint).frame(width: 9, height: 9); Text("\(l) \(Int(g.rounded())) g").font(.subheadline.weight(.semibold)).monospacedDigit() }
    }
}

// MARK: marker tiles and the picker they open

private struct StepTile: View {
    let step: BuildStep
    let subtitle: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                step.strip.frame(height: 6)
                ZStack(alignment: .bottomTrailing) {
                    Circle().fill(step.strip.opacity(0.22)).frame(width: 46, height: 46).overlay(Text(step.emoji).font(.title2))
                    Image(systemName: "plus.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .green).font(.callout).offset(x: 4, y: 4)
                }
                .padding(.top, 2)
                Text("Add \(step.title)").font(.footnote.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(subtitle ?? "Pick one").font(.caption2).foregroundStyle(subtitle == nil ? .tertiary : .secondary).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel("Add \(step.title)").accessibilityValue(subtitle ?? "nothing picked")
    }
}

private struct PickerSheet: View {
    let step: BuildStep
    let groups: [BuilderGroup]
    @Binding var state: BuilderState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups) { g in
                    Section(groups.count > 1 ? g.name.capitalized : (g.allowsMultiple ? "Pick as many as you like" : "Pick one")) {
                        ForEach(g.components) { c in
                            let on = state.amount(of: c) > 0
                            Button { if on { state.set(c, to: 0) } else { state.add(c, in: g) } } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.name).foregroundStyle(.primary)
                                        Text("\(Int(c.nutrition.kcal.rounded())) kcal · \(Int(c.nutrition.protein.rounded())) g protein").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.green : Color.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add \(step.title)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Tap a mound: its amount, with − number + (regular = 1; tap the number to type).
private struct AmountSheet: View {
    let component: BuilderComponent
    @Binding var state: BuilderState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            AmountRow(component: component, amount: state.amount(of: component),
                      step: { state.step(component, by: $0) }, set: { state.set(component, to: $0) })
            Button("Remove", role: .destructive) { state.set(component, to: 0); dismiss() }
            Button("Done") { dismiss() }.buttonStyle(.healthPrimary)
        }
        .padding().presentationDetents([.height(230)])
        .onChange(of: state.amount(of: component)) { _, a in if a == 0 { dismiss() } }
    }
}

/// "Grilled Chicken   − [ 1 ] +". The number box keeps one width whatever it holds, so − and + never move under your thumb.
private struct AmountRow: View {
    let component: BuilderComponent
    let amount: Double
    let step: (Int) -> Void
    let set: (Double) -> Void
    @State private var editing = false
    @State private var text = ""
    @FocusState private var focused: Bool

    private func fmt(_ a: Double) -> String { a.formatted(.number.precision(.fractionLength(0...2))) }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(component.name).lineLimit(2)
                Text("\(Int((component.nutrition.kcal * amount).rounded())) kcal" + (component.unit.map { $0.count <= 14 ? " · \($0)" : "" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 4)
            Button { step(-1) } label: { Image(systemName: "minus.circle.fill").font(.title2) }
                .buttonStyle(.borderless).accessibilityLabel("Less \(component.name)")
            numberBox
            Button { step(1) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                .buttonStyle(.borderless).accessibilityLabel("More \(component.name)")
        }
    }

    private var numberBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color(.tertiarySystemFill))
            if editing {
                TextField("", text: $text).focused($focused).keyboardType(.decimalPad).multilineTextAlignment(.center).monospacedDigit()
                    .onSubmit { commit() }                                                                         // return saves
                    .onKeyPress(.escape) { editing = false; return .handled }                                      // esc cancels
                    .onChange(of: focused) { _, f in if !f { editing = false } }
                    .toolbar { ToolbarItemGroup(placement: .keyboard) {
                        Button("Cancel") { editing = false }
                        Spacer()
                        Button("Save") { commit() }
                    } }
            } else {
                Text(fmt(amount)).monospacedDigit().onTapGesture { text = fmt(amount); editing = true; focused = true }
            }
        }
        .frame(width: 56, height: 34)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(component.name) amount").accessibilityValue(fmt(amount))
        .accessibilityHint("Double tap to type an amount")
    }

    private func commit() { if let v = BuilderState.parseAmount(text) { set(v) }; editing = false }
}

// MARK: the illustration: a container seen from above, the base filling it, each other pick as its own mound

private struct BuildArt: View {
    let menu: ChainBuilderMenu
    let state: BuilderState
    let shape: ItemType.Shape
    let animated: Bool
    let onTap: (BuilderComponent) -> Void

    private var all: [BuilderComponent] { menu.groups.flatMap(\.components).filter { state.amount(of: $0) > 0 } }
    /// Rice, or beans when there is no rice, or the bread, fills the container as its texture.
    private var base: BuilderComponent? {
        all.first { $0.group.lowercased() == "rice" } ?? all.first { $0.group.lowercased() == "beans" } ?? all.first { $0.group.lowercased() == "breads" }
    }
    private var mounds: [BuilderComponent] { all.filter { !$0.isContainerPiece && $0.id != base?.id } }
    private var summary: String {
        "Build with " + (all.isEmpty ? "nothing picked" : all.map { "\($0.shortName), \($0.name == "" ? "" : amountText(state.amount(of: $0)))" }.joined(separator: "; "))
    }
    private func amountText(_ a: Double) -> String { "amount " + a.formatted(.number.precision(.fractionLength(0...2))) }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Canvas { ctx, size in draw(&ctx, size) }
                ForEach(Array(mounds.enumerated()), id: \.element.id) { i, c in
                    let p = slot(i, mounds.count, w, h)
                    Button { onTap(c) } label: {
                        VStack(spacing: 2) {
                            Mound(name: c.name, group: c.group).frame(width: 66, height: 50)
                            let a = state.amount(of: c)
                            Text(c.shortName + (a == 1 ? "" : " · \(a.formatted(.number.precision(.fractionLength(0...2))))"))
                                .font(.caption2.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(.black.opacity(0.75), in: Capsule())
                        }
                    }
                    .buttonStyle(.plain).position(x: p.x, y: p.y)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("\(c.name), \(amountText(state.amount(of: c)))").accessibilityHint("Opens the amount editor")
                }
                if let b = base {
                    Text("\(b.shortName), under it all").font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 4).background(.black.opacity(0.75), in: Capsule())
                        .position(x: w / 2, y: h - 12)
                }
                if all.isEmpty { Text("Pick something to start your build").font(.subheadline).foregroundStyle(.secondary).position(x: w / 2, y: h / 2) }
            }
            .animation(animated ? .snappy : nil, value: all.map(\.id))
        }
        .accessibilityElement(children: .contain)
    }

    private func slot(_ i: Int, _ n: Int, _ w: CGFloat, _ h: CGFloat) -> CGPoint {
        if shape == .roll {
            let x = w * (0.14 + 0.72 * (n == 1 ? 0.5 : CGFloat(i) / CGFloat(n - 1)))
            return CGPoint(x: x, y: h / 2 + (i % 2 == 0 ? -34 : 34))
        }
        let R = min(w, h - 24) / 2 - 36
        if n == 1 { return CGPoint(x: w / 2, y: h / 2 - 8) }
        let ring = n > 6 && i >= 6 ? 0.0 : 1.0, idx = n > 6 && i >= 6 ? i - 6 : i, cnt = n > 6 ? (ring == 1 ? 6 : n - 6) : n
        let r = ring == 1 ? R : R * 0.42, a = Double(idx) / Double(cnt) * 2 * .pi - .pi / 2 + (ring == 1 ? 0 : .pi / 6)
        return CGPoint(x: w / 2 + r * CGFloat(cos(a)), y: (h - 24) / 2 + r * CGFloat(sin(a)))
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height - 24
        let wood = Color(red: 0.55, green: 0.38, blue: 0.22), rim = Color(red: 0.74, green: 0.56, blue: 0.34)
        let fill = Self.baseColor(base)
        let interior: Path
        switch shape {
        case .roll:
            let outer = Path(roundedRect: CGRect(x: 6, y: h * 0.18, width: w - 12, height: h * 0.64), cornerRadius: h * 0.32)
            ctx.fill(outer, with: .color(Color(red: 0.80, green: 0.60, blue: 0.34))); ctx.stroke(outer, with: .color(Color(red: 0.62, green: 0.42, blue: 0.22)), lineWidth: 3)
            interior = Path(roundedRect: CGRect(x: 22, y: h * 0.28, width: w - 44, height: h * 0.44), cornerRadius: h * 0.22)
        default:
            let R = min(w, h) / 2 - 4, c = CGPoint(x: w / 2, y: h / 2)
            let outer = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
            if shape == .tortilla { ctx.fill(outer, with: .color(Color(red: 0.95, green: 0.88, blue: 0.74))); ctx.stroke(outer, with: .color(Color(red: 0.80, green: 0.68, blue: 0.48)), lineWidth: 3) }
            else { ctx.fill(outer, with: .linearGradient(Gradient(colors: [rim, wood]), startPoint: .zero, endPoint: CGPoint(x: w, y: h))) }
            let r2 = R * (shape == .tortilla ? 0.9 : 0.82)
            interior = Path(ellipseIn: CGRect(x: c.x - r2, y: c.y - r2, width: r2 * 2, height: r2 * 2))
        }
        let inner: Color = shape == .roll || shape == .tortilla ? fill ?? Color(red: 0.93, green: 0.84, blue: 0.64) : (fill ?? (shape == .salad ? Color(red: 0.30, green: 0.52, blue: 0.26) : Color(red: 0.36, green: 0.26, blue: 0.18)))
        ctx.fill(interior, with: .color(inner))
        // texture: seeded specks across the interior so the base reads as rice, beans or crumb and not a flat fill
        var j = Jitter(seed: UInt64(truncatingIfNeeded: (base?.name ?? "x").hashValue &* 31 &+ shape.hashValue))
        let b = interior.boundingRect
        var clip = ctx; clip.clip(to: interior)
        let kind = Self.baseKind(base)
        for _ in 0..<(kind == .none ? 0 : 140) {
            let p = CGPoint(x: b.minX + j.next() * b.width, y: b.minY + j.next() * b.height)
            let s = kind == .beans ? 7 + j.next() * 4 : 4 + j.next() * 3
            clip.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: s * (kind == .rice ? 1.6 : 1), height: s)),
                      with: .color(Self.speck(kind, j.next())))
        }
        ctx.stroke(interior, with: .color(.black.opacity(0.18)), lineWidth: 2)
    }

    enum BaseKind { case rice, beans, bread, none }
    static func baseKind(_ c: BuilderComponent?) -> BaseKind {
        switch c?.group.lowercased() { case "rice": .rice; case "beans": .beans; case "breads": .bread; default: .none }
    }
    static func baseColor(_ c: BuilderComponent?) -> Color? {
        guard let c else { return nil }
        let n = c.name.lowercased()
        switch baseKind(c) {
        case .rice: return n.contains("brown") ? Color(red: 0.78, green: 0.64, blue: 0.46) : Color(red: 0.95, green: 0.92, blue: 0.82)
        case .beans: return Color(red: 0.34, green: 0.22, blue: 0.27)
        case .bread: return n.contains("multigrain") ? Color(red: 0.72, green: 0.55, blue: 0.34) : Color(red: 0.90, green: 0.76, blue: 0.52)
        case .none: return nil
        }
    }
    static func speck(_ k: BaseKind, _ t: Double) -> Color {
        switch k {
        case .rice: Color(white: 1, opacity: 0.55 + 0.4 * t)
        case .beans: t < 0.5 ? Color(red: 0.22, green: 0.13, blue: 0.18) : Color(red: 0.48, green: 0.32, blue: 0.38)
        case .bread: Color(red: 0.70, green: 0.50, blue: 0.28, opacity: 0.35 + 0.3 * t)
        case .none: .clear
        }
    }
}

/// A small illustrated heap for one pick: chunks, shreds, beans, leaves, dice or a blob, coloured by what it is.
private struct Mound: View {
    let name: String, group: String
    var body: some View {
        Canvas { ctx, size in
            let n = name.lowercased(), g = group.lowercased()
            var j = Jitter(seed: UInt64(truncatingIfNeeded: name.hashValue))
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func at(_ spread: Double) -> CGPoint { CGPoint(x: c.x + (j.next() - 0.5) * size.width * spread, y: c.y + (j.next() - 0.5) * size.height * spread) }
            func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
            if has("sour cream", "mayo", "ranch", "vinaigrette", "sauce", "dressing", "mustard", "oil", "vinegar") && !has("onion") {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 24, y: c.y - 14, width: 48, height: 28)), with: .color(Color(red: 0.96, green: 0.94, blue: 0.86))); return
            }
            if has("guac", "avocado") { ctx.fill(Path(ellipseIn: CGRect(x: c.x - 26, y: c.y - 16, width: 52, height: 32)), with: .color(Color(red: 0.50, green: 0.68, blue: 0.28))); return }
            let (color, kind): (Color, Int) = {   // kind: 0 chunks, 1 shreds, 2 ovals, 3 leaves, 4 dice
                if has("barbacoa", "carnitas", "pastrami", "roast beef", "brisket") { return (Color(red: 0.50, green: 0.28, blue: 0.16), 1) }
                if has("chicken") { return (Color(red: 0.93, green: 0.74, blue: 0.44), 0) }
                if has("steak", "beef", "meatball", "patty") { return (Color(red: 0.52, green: 0.30, blue: 0.20), 0) }
                if has("ham", "salami", "pepperoni", "bacon", "turkey", "club", "cold cut", "egg", "tuna", "sofritas") { return (Color(red: 0.86, green: 0.50, blue: 0.46), 0) }
                if has("bean") { return (Color(red: 0.34, green: 0.22, blue: 0.27), 2) }
                if has("cheese", "queso", "american", "provolone", "pepperjack", "cheddar", "parmesan") { return (Color(red: 0.97, green: 0.78, blue: 0.22), 1) }
                if has("salsa", "tomato", "pico", "onion", "pepper", "jalape") { return (Color(red: 0.84, green: 0.25, blue: 0.20), 4) }
                if has("corn") { return (Color(red: 0.98, green: 0.82, blue: 0.20), 4) }
                if g == "vegetables" || has("lettuce", "romaine", "spinach", "greens", "cucumber", "fajita", "cilantro") { return (Color(red: 0.36, green: 0.66, blue: 0.30), 3) }
                return (Color(red: 0.75, green: 0.55, blue: 0.35), 0)
            }()
            for _ in 0..<12 {
                let p = at(0.55), t = j.next()
                let col = color.opacity(0.78 + 0.22 * t)
                switch kind {
                case 1: var path = Path(); path.move(to: p); path.addQuadCurve(to: CGPoint(x: p.x + 14, y: p.y + 4), control: CGPoint(x: p.x + 6, y: p.y - 8)); ctx.stroke(path, with: .color(col), lineWidth: 3.5)
                case 2: ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 3, width: 9, height: 6)), with: .color(col))
                case 3: ctx.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 5, width: 16, height: 9)), with: .color(col)); ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 5, width: 16, height: 9)), with: .color(.black.opacity(0.15)), lineWidth: 0.5)
                case 4: ctx.fill(Path(roundedRect: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6), cornerRadius: 1.5), with: .color(col))
                default: ctx.fill(Path(roundedRect: CGRect(x: p.x - 7, y: p.y - 5, width: 14, height: 10), cornerRadius: 4), with: .color(col))
                }
            }
        }
    }
}

/// A seeded 0...1 generator, so a mound or texture looks the same every time it is drawn.
private struct Jitter {
    var s: UInt64
    init(seed: UInt64) { s = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double((s >> 33) & 0xFFFFF) / Double(0xFFFFF)
    }
}

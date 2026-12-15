import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Which chains have a build-your-own screen: the ones whose component data ships in the app (`data/chains/<name>.json`).
enum ChainMenuStore {
    private static let files = ["subway": "subway", "chipotle": "chipotle"]
    static func menu(for place: String) -> ChainBuilderMenu? {
        guard let file = files.first(where: { place.lowercased().contains($0.key) })?.value,
              let url = Bundle.main.url(forResource: file, withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? ChainBuilderMenu(json: data)
    }
}

/// Build-your-own: a container that fills as you add pieces, one card per step, and a running total.
struct ChainBuilderView: View {
    let menu: ChainBuilderMenu
    let meal: Meal
    let day: Date

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var state = BuilderState()
    @State private var footlong = false
    @State private var saved = false

    private static let hidden: Set<String> = ["kids", "drinks", "sides"]
    private var groups: [BuilderGroup] { menu.groups.filter { !Self.hidden.contains($0.name.lowercased()) } }
    private var isSub: Bool { menu.chain.lowercased().contains("subway") }
    private var total: Nutrition { state.total(in: menu) }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.cardGap) {
                ContainerArt(menu: menu, state: state, sub: isSub, animated: !reduceMotion)
                    .frame(height: 150).healthCard()
                if isSub {
                    Picker("Size", selection: $footlong) { Text("6-inch").tag(false); Text("Footlong").tag(true) }.pickerStyle(.segmented)
                }
                ForEach(groups) { g in GroupCard(group: g, state: $state) }
            }
            .padding(.horizontal).padding(.bottom, 24)
        }
        .healthPage()
        .navigationTitle(menu.chain).navigationBarTitleDisplayMode(.inline)
        .onChange(of: footlong) { _, v in state.sizeFactor = v ? 2 : 1 }
        .safeAreaInset(edge: .bottom) { totalBar }
        .sensoryFeedback(.success, trigger: saved)
    }

    private var totalBar: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(total.kcal.rounded())) kcal").font(.title2.bold()).monospacedDigit().foregroundStyle(Theme.Palette.calories)
                Spacer()
                Text("P \(Int(total.protein.rounded())) · C \(Int(total.carbs.rounded())) · F \(Int(total.fat.rounded())) g").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            Button { FoodRepository.quickAdd(total, meal: meal, day: day, context: context); saved.toggle(); dismiss() } label: {
                Text("Add to \(meal.name)").frame(maxWidth: .infinity)
            }
            .buttonStyle(.healthPrimary).disabled(state.amounts.isEmpty)
        }
        .padding().background(.bar)
    }
}

// MARK: one step: chosen pieces with − number +, and a menu to add more

private struct GroupCard: View {
    let group: BuilderGroup
    @Binding var state: BuilderState

    private var title: String {
        switch group.name.lowercased() { case "proteins", "protein": "Meat"; case "breads": "Bread"; default: group.name.capitalized }
    }
    private var chosen: [BuilderComponent] { group.components.filter { state.amount(of: $0) > 0 } }
    private var rest: [BuilderComponent] { group.components.filter { state.amount(of: $0) == 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if !rest.isEmpty {
                    Menu {
                        ForEach(rest) { c in Button(c.name) { state.add(c, in: group) } }
                    } label: { Label(group.allowsMultiple ? "Add \(title.lowercased())" : "Choose", systemImage: "plus.circle.fill") }
                        .buttonStyle(.healthSecondary).fixedSize()
                }
            }
            ForEach(chosen) { c in
                AmountRow(component: c, amount: state.amount(of: c),
                          step: { state.step(c, by: $0) }, set: { state.set(c, to: $0) })
            }
            if chosen.isEmpty { Text("None").font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).healthCard()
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
                Text("\(Int((component.nutrition.kcal * amount).rounded())) kcal" + (component.unit.map { $0.count <= 14 ? " · \($0)" : "" } ?? "")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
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
                    .onSubmit { if let v = BuilderState.parseAmount(text) { set(v) }; editing = false }          // return saves
                    .onKeyPress(.escape) { editing = false; return .handled }                                    // esc cancels
                    .onChange(of: focused) { _, f in if !f { editing = false } }
                    .toolbar { ToolbarItemGroup(placement: .keyboard) {
                        Button("Cancel") { editing = false }
                        Spacer()
                        Button("Save") { if let v = BuilderState.parseAmount(text) { set(v) }; editing = false }
                    } }
            } else {
                Text(fmt(amount)).monospacedDigit().onTapGesture { text = fmt(amount); editing = true; focused = true }
            }
        }
        .frame(width: 56, height: 34)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(component.name) amount").accessibilityValue(fmt(amount))
        .accessibilityHint("Double tap to type an amount")
    }
}

// MARK: the container, filling as pieces are added

private struct ContainerArt: View {
    let menu: ChainBuilderMenu
    let state: BuilderState
    let sub: Bool
    let animated: Bool

    private static let tints: [Color] = [
        Color(red: 0.86, green: 0.70, blue: 0.45), Color(red: 0.78, green: 0.36, blue: 0.30), Color(red: 0.98, green: 0.80, blue: 0.30),
        Color(red: 0.45, green: 0.70, blue: 0.35), Color(red: 0.90, green: 0.55, blue: 0.25), Color(red: 0.62, green: 0.45, blue: 0.70),
        Color(red: 0.35, green: 0.62, blue: 0.75), Color(red: 0.70, green: 0.62, blue: 0.50)
    ]

    /// One band per chosen piece, in menu order; thicker for more calories.
    private var layers: [(id: String, color: Color, weight: Double)] {
        var out: [(String, Color, Double)] = []
        for (gi, g) in menu.groups.enumerated() {
            for c in g.components { let a = state.amount(of: c); if a > 0 { out.append((c.id, Self.tints[gi % Self.tints.count], max(8, (c.nutrition.kcal * a).squareRoot() * 2))) } }
        }
        return out
    }
    private var summary: String {
        let n = layers.count
        return n == 0 ? "Empty \(sub ? "sub" : "bowl")" : "\(sub ? "Sub" : "Bowl") with \(n) \(n == 1 ? "item" : "items")"
    }

    var body: some View {
        Canvas { ctx, size in
            let shape: Path = sub
                ? Path(roundedRect: CGRect(x: 8, y: size.height * 0.2, width: size.width - 16, height: size.height * 0.6), cornerRadius: size.height * 0.3)
                : bowlPath(size)
            ctx.stroke(shape, with: .color(.secondary.opacity(0.6)), lineWidth: 3)
            ctx.clip(to: shape)
            let box = shape.boundingRect
            let totalW = layers.reduce(0) { $0 + $1.weight }, scale = totalW > 0 ? min(1, box.height / totalW) : 1
            var y = box.maxY
            for l in layers {
                let h = l.weight * scale; y -= h
                ctx.fill(Path(CGRect(x: box.minX, y: y, width: box.width, height: h + 1)), with: .color(l.color))
            }
        }
        .animation(animated ? .snappy : nil, value: layers.map(\.id))
        .accessibilityElement().accessibilityLabel(summary)
    }

    private func bowlPath(_ size: CGSize) -> Path {
        var p = Path()
        let r = min(size.width / 2 - 8, size.height * 0.85)
        let cx = size.width / 2, top = size.height * 0.1
        p.move(to: CGPoint(x: cx - r, y: top))
        p.addLine(to: CGPoint(x: cx + r, y: top))
        p.addArc(center: CGPoint(x: cx, y: top), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        return p
    }
}

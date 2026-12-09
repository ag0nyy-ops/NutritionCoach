import SwiftUI
import SwiftData
import Charts
import NutritionCore
import NutritionModels
import HealthDesign

// The three nutrient cards on Summary (Electrolytes, Key Minerals, Vitamins), the screen each one opens, and the daily nutrient
// screen that shows every group with sodium, potassium and magnesium on top.
//
// A nutrient none of the day's foods list is "Not logged": no bar, no number and no "Low" flag, because we don't know it was low.

extension NutrientBoardGroup {
    var symbol: String {
        switch self { case .electrolytes: "bolt.heart.fill"; case .keyMinerals: "diamond.fill"; case .vitamins: "pills.fill"; case .other: "leaf.fill" }
    }
    var tint: Color {
        switch self { case .electrolytes: .teal; case .keyMinerals: .cyan; case .vitamins: .orange; case .other: .green }
    }
    var route: SummaryRoute {
        switch self { case .electrolytes: .electrolytes; case .keyMinerals: .keyMinerals; case .vitamins: .vitamins; case .other: .nutrients }
    }
}

extension NutrientStanding {
    /// The flag's color. Always shown next to its word ("Low", "Over"), never alone.
    var tint: Color {
        switch self {
        case .under: Theme.Palette.recoveryStrained
        case .overLimit: Theme.Palette.recoveryLow
        case .onTarget: Theme.Palette.recoveryReady
        case .noTarget, .notLogged: .secondary
        }
    }
}

enum NutrientFormat {
    /// "1,240 mg", "2.4 mcg", "0.89 mg".
    static func amount(_ v: Double, _ u: NutrientUnit) -> String {
        let digits = v >= 100 ? 0 : (v >= 10 ? 1 : 2)
        return v.formatted(.number.precision(.fractionLength(0...digits))) + " " + u.rawValue
    }
    /// "1,240 of 2,300 mg" (a "+" when some foods don't list it, so the total is at least that).
    static func progress(_ p: NutrientProgress) -> String {
        guard let a = p.amount else { return "Not logged" }
        let shown = amount(a, p.nutrient.unit) + (p.partial ? "+" : "")
        guard let goal = p.target?.goal else { return shown }
        let digits = a >= 100 ? 0 : (a >= 10 ? 1 : 2)
        return a.formatted(.number.precision(.fractionLength(0...digits))) + (p.partial ? "+" : "") + " of " + amount(goal, p.nutrient.unit)
    }
}

/// One nutrient with its bar: the name, "1,240 of 2,300 mg" and a "Low" or "Over" flag.
struct NutrientProgressRow: View {
    let row: NutrientProgress
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(row.nutrient.displayName).font(highlighted ? .subheadline.weight(.semibold) : .subheadline).lineLimit(1)
                Spacer(minLength: 8)
                if row.amount == nil {
                    Text("Not logged").font(.subheadline).italic().foregroundStyle(.tertiary)
                } else {
                    Text(NutrientFormat.progress(row)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    if row.standing == .under || row.standing == .overLimit {
                        Text(row.standing.label).font(.caption.weight(.semibold)).foregroundStyle(row.standing.tint)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(row.standing.tint.opacity(0.15), in: .capsule)
                    }
                }
            }
            if row.amount != nil, row.target?.goal != nil {
                ProgressView(value: min(row.fraction, 1)).tint(row.standing == .noTarget ? .secondary : row.standing.tint)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let a = row.amount else { return "\(row.nutrient.displayName), not logged" }
        var s = "\(row.nutrient.displayName), \(NutrientFormat.amount(a, row.nutrient.unit))\(row.partial ? " or more" : "")"
        if let t = row.target { s += ", target \(t.text(row.nutrient.unit))" }
        if row.standing == .under || row.standing == .overLimit { s += ", \(row.standing.label)" }
        return s
    }
}

/// A Summary card for one group: every nutrient in it, the ones furthest under target first, "Not logged" ones last.
struct NutrientGroupCard: View {
    let group: NutrientBoardGroup
    let amounts: NutrientAmounts
    let partial: Set<String>
    let targets: [Nutrient: NutrientTarget]

    private var rows: [NutrientProgress] {
        NutrientBoard.sortedByNeed(NutrientBoard.rows(group.nutrients, amounts: amounts, partial: partial, targets: targets))
    }
    private var trailing: String {
        let r = rows
        if r.allSatisfy({ $0.amount == nil }) { return "Nothing logged" }
        let low = r.filter { $0.standing == .under }.count, over = r.filter { $0.standing == .overLimit }.count
        switch (low, over) {
        case (0, 0): return "On target"
        case (_, 0): return "\(low) low"
        case (0, _): return "\(over) over"
        default: return "\(low) low, \(over) over"
        }
    }

    var body: some View {
        NavigationLink(value: group.route) {
            SummaryCard(title: group.title, symbol: group.symbol, tint: group.tint, trailing: trailing) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows) { r in NutrientProgressRow(row: r, highlighted: NutrientBoardGroup.highlighted.contains(r.nutrient)) }
                }
            }
        }
    }
}

/// The full view for one group, or (group nil) the day's whole board with sodium, potassium and magnesium on top.
/// Each row has a bar for what you ate and a line at each end of the target (the floor, and the ceiling when there is one).
struct NutrientDetailScreen: View {
    let group: NutrientBoardGroup?
    let day: Date
    @Query private var entries: [LogEntry]
    @State private var targets = NutrientTargetStore.targets()
    @State private var editing = false

    init(group: NutrientBoardGroup?, day: Date) {
        self.group = group; self.day = day
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == day }, sort: \LogEntry.timestamp)
    }

    var body: some View {
        let sum = NutrientMath.sum(entries.map(\.panel))
        List {
            if group == nil {
                Section {
                    ForEach(NutrientBoard.rows(NutrientBoardGroup.highlighted, amounts: sum.values, partial: sum.partial, targets: targets)) {
                        NutrientChartRow(row: $0, highlighted: true)
                    }
                } header: { Text("Key Electrolytes") }
            }
            ForEach(group.map { [$0] } ?? NutrientBoardGroup.allCases) { g in
                Section {
                    let rows = NutrientBoard.sortedByNeed(NutrientBoard.rows(g.nutrients.filter { group != nil || !NutrientBoardGroup.highlighted.contains($0) },
                                                                             amounts: sum.values, partial: sum.partial, targets: targets))
                    ForEach(rows) { NutrientChartRow(row: $0, highlighted: NutrientBoardGroup.highlighted.contains($0.nutrient)) }
                } header: { if group == nil { Text(g.title) } }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Not logged means none of the day's foods list it, so it isn't counted as low. A + means only some foods list it, so the real total is at least that. Added sugar stays in this app; Health has no type for it.")
            }
        }
        .navigationTitle(group?.title ?? "Nutrients").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit Targets") { editing = true } } }
        .sheet(isPresented: $editing, onDismiss: { targets = NutrientTargetStore.targets() }) {
            NavigationStack { NutrientTargetsEditor(groups: group.map { [$0] } ?? NutrientBoardGroup.allCases, inSheet: true) }
        }
    }
}

/// A board row with a Swift Charts bar: the amount as a bar, the target's ends as lines.
struct NutrientChartRow: View {
    let row: NutrientProgress
    var highlighted = false

    private var scaleMax: Double {
        max(row.amount ?? 0, row.target?.high ?? 0, row.target?.low ?? 0, 1) * 1.15
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NutrientProgressRow(row: row, highlighted: highlighted)
            if let a = row.amount, let t = row.target, !t.isEmpty {
                Chart {
                    BarMark(xStart: .value("Start", 0), xEnd: .value("Eaten", min(a, scaleMax)), y: .value("Nutrient", row.nutrient.displayName))
                        .foregroundStyle(row.standing.tint).cornerRadius(4)
                    if let lo = t.low { RuleMark(x: .value("Target", lo)).foregroundStyle(.primary.opacity(0.6)).lineStyle(.init(lineWidth: 2)) }
                    if let hi = t.high { RuleMark(x: .value(t.highIsLimit ? "Limit" : "Upper end", hi)).foregroundStyle(.primary.opacity(0.6)).lineStyle(.init(lineWidth: 2, dash: [3, 2])) }
                }
                .chartXScale(domain: 0...scaleMax).chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
                .frame(height: highlighted ? 18 : 12)
                .accessibilityHidden(true)
            }
            if let t = row.target {
                Text("Target: \(t.text(row.nutrient.unit))").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, highlighted ? 4 : 0)
    }
}

/// Settings > Nutrient Targets: change any group's targets, reset one, or reset them all.
struct NutrientTargetsEditor: View {
    var groups: [NutrientBoardGroup] = NutrientBoardGroup.allCases
    var inSheet = false
    @Environment(\.dismiss) private var dismiss
    @State private var targets = NutrientTargetStore.targets()
    @State private var overrides = NutrientTargetStore.overrides()
    @State private var confirmReset = false

    var body: some View {
        Form {
            ForEach(groups) { g in
                Section(g.title) {
                    ForEach(g.nutrients) { n in
                        NavigationLink {
                            NutrientTargetForm(nutrient: n, onSave: reload)
                        } label: {
                            HStack {
                                Text(n.displayName)
                                Spacer()
                                Text(targets[n]?.text(n.unit) ?? "No target").foregroundStyle(.secondary).monospacedDigit()
                                if overrides[n.rawValue] != nil { Image(systemName: "pencil.circle.fill").foregroundStyle(.tint).accessibilityLabel("Changed") }
                            }
                        }
                    }
                }
            }
            Section {
                Button("Reset All to Defaults", role: .destructive) { confirmReset = true }.disabled(overrides.isEmpty)
            } footer: {
                Text("Defaults are the US Dietary Reference Intakes for a 14 to 18 year old male, with your ranges for the electrolytes, fiber, added sugar and caffeine.")
            }
        }
        .navigationTitle("Nutrient Targets").navigationBarTitleDisplayMode(.inline)
        .toolbar { if inSheet { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
        .confirmationDialog("Reset every nutrient target?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset All", role: .destructive) { NutrientTargetStore.resetAll(); reload() }
        }
    }

    private func reload() { targets = NutrientTargetStore.targets(); overrides = NutrientTargetStore.overrides() }
}

/// One nutrient's target: a floor, a ceiling, and whether going over the ceiling counts as "Over".
struct NutrientTargetForm: View {
    let nutrient: Nutrient
    var onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var low = ""
    @State private var high = ""
    @State private var limit = false

    var body: some View {
        Form {
            Section {
                NumberRow(label: "At least", text: $low, unit: nutrient.unit.rawValue)
                NumberRow(label: "Up to", text: $high, unit: nutrient.unit.rawValue)
                Toggle("Over the top end is too much", isOn: $limit).disabled(parseNumber(high) == nil)
            } footer: {
                Text("Leave both blank for no target. Default: \(NutrientTargets.defaults[nutrient]?.text(nutrient.unit) ?? "none").")
            }
            Section {
                Button("Reset to Default") { NutrientTargetStore.set(nil, for: nutrient); onSave(); dismiss() }
            }
        }
        .keyboardDone()
        .navigationTitle(nutrient.displayName).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid) } }
        .onAppear {
            let t = NutrientTargetStore.targets()[nutrient]
            low = t?.low.map(NumFmt.amount) ?? ""; high = t?.high.map(NumFmt.amount) ?? ""; limit = t?.highIsLimit ?? false
        }
    }

    private var valid: Bool {
        let lo = parseNumber(low), hi = parseNumber(high)
        if !low.isEmpty, lo == nil { return false }
        if !high.isEmpty, hi == nil { return false }
        if let lo, let hi, lo > hi { return false }
        return true
    }

    private func save() {
        let hi = parseNumber(high)
        NutrientTargetStore.set(NutrientTarget(low: parseNumber(low), high: hi, highIsLimit: hi != nil && limit), for: nutrient)
        onSave(); dismiss()
    }
}

import SwiftUI
import SwiftData
import Charts
import NutritionCore
import NutritionModels

private extension PhaseKind {
    var color: Color { switch self { case .cut: .pink; case .maintain: .blue; case .leanBulk: .green } }
    var blurb: String {
        switch self {
        case .cut: "Lose body fat at a steady, capped rate."
        case .maintain: "Hold weight, let hunger and training recover."
        case .leanBulk: "Slow gain to limit fat."
        }
    }
}

/// Diet phases: cut → maintain → lean bulk blocks with dates, a projected weight line, targets that switch at each boundary.
struct PhasesView: View {
    @Environment(\.modelContext) private var context
    @State private var phases = StrategyStore.phases
    @State private var selected: UUID?
    @State private var editing: DietPhase?
    @State private var adding = false
    @State private var confirmDelete = false
    private var prefs = TrendPrefs()
    private var model = ExpenditureModel.shared

    private var unit: WeightUnit { prefs.unit }
    private var sorted: [DietPhase] { PhasePlan.sorted(phases) }
    private var current: DietPhase? { sorted.first { $0.id == selected } ?? PhasePlan.active(sorted, on: .now) ?? sorted.first }
    private var cal: Calendar { .current }
    private var today: Date { cal.startOfDay(for: .now) }
    private var currentKg: Double? { model.snapshot.trend.last?.trendKg }
    private var spanText: String {
        guard let f = sorted.first, let l = sorted.last else { return "" }
        let weeks = (cal.dateComponents([.day], from: cal.startOfDay(for: f.start), to: l.end()).day ?? 0 + 1) / 7 + 1
        return "\(f.start.formatted(.dateTime.month(.abbreviated).year())) – \(l.end().formatted(.dateTime.month(.abbreviated).year())) · \(weeks) weeks"
    }

    var body: some View {
        List {
            if sorted.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No Phases", systemImage: "calendar")
                    } description: {
                        Text("Chain a cut, a maintenance break and a lean bulk. Targets switch when each phase starts.")
                    } actions: {
                        Button("Add a Phase") { adding = true }.buttonStyle(.borderedProminent).tint(.actionGreen)
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(sorted) { p in
                        Button { selected = p.id } label: {
                            HStack {
                                Image(systemName: "circle.fill").foregroundStyle(p.kind.color).font(.caption)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.kind.title)
                                    Text("\(p.start.formatted(.dateTime.month(.abbreviated).day())) – \(p.end().formatted(.dateTime.month(.abbreviated).day())) · \(p.weeks) weeks").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if current?.id == p.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .foregroundStyle(.primary)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { selected = p.id; confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                            Button("Edit", systemImage: "pencil") { editing = p }.tint(.blue)
                        }
                    }
                } header: { Text(spanText) }
                if let p = current { detailSection(p) }
                Section("Projected Weight") { projectionContent }
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                let issues = PhasePlan.issues(sorted)
                if !issues.isEmpty { Section { ForEach(issues, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) } } }
                Section { } footer: { Text("Targets update at the start of each phase. Weekly check-ins keep adjusting within a phase.") }
            }
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .navigationTitle("Diet Phases").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add Phase", systemImage: "plus") { adding = true }.tint(.primary) } }
        .sheet(isPresented: $adding) { PhaseEditor(phase: nil, existing: sorted, unit: unit) { save($0) }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .sheet(item: $editing) { p in PhaseEditor(phase: p, existing: sorted.filter { $0.id != p.id }, unit: unit) { save($0) }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .confirmationDialog("Delete this phase?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Phase", role: .destructive) { if let p = current { phases.removeAll { $0.id == p.id }; StrategyStore.phases = phases; selected = nil; Task { await PhaseSync.run(context: context) } } }
        }
        .task { await model.refresh(context) }
    }

    private func save(_ p: DietPhase) {
        let old = phases.first { $0.id == p.id }
        if let i = phases.firstIndex(where: { $0.id == p.id }) { phases[i] = p } else { phases.append(p) }
        StrategyStore.phases = phases
        selected = p.id
        // Only an edit that changes what today's plan asks for re-writes today's targets; adding or editing a future or finished phase never does.
        if PhasePlan.editNeedsReplan(old: old, new: p, phases: phases, today: .now) { SharedStore.defaults.removeObject(forKey: SettingsKey.lastPhaseApplied) }
        Task { await PhaseSync.run(context: context) }
    }

    private func detailSection(_ p: DietPhase) -> some View {
        let week = max(1, (cal.dateComponents([.day], from: cal.startOfDay(for: p.start), to: today).day ?? 0) / 7 + 1)
        let isActive = PhasePlan.active(sorted, on: today)?.id == p.id
        let rateText = p.rateKgPerWeek == 0 ? "0.0 \(unit.rawValue)/wk" : Fmt.rate(p.rateKgPerWeek, unit)
        return Section {
            if isActive { LabeledContent("Now", value: "Week \(min(week, p.weeks)) of \(p.weeks)") }
            LabeledContent("Length", value: "\(p.weeks) weeks")
            LabeledContent("Rate", value: rateText)
            LabeledContent("Target", value: p.goalKg.map { "\(Fmt.weight($0, unit)) \(unit.rawValue)" } ?? "—")
            Button("Edit Phase", systemImage: "pencil") { editing = p }
            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Phase", systemImage: "trash").foregroundStyle(.red) }
        } header: { Text(p.kind.title) } footer: { Text(p.kind.blurb) }
    }

    @ViewBuilder private var projectionContent: some View {
        if let kg = currentKg {
            let pts = PhasePlan.projection(sorted, today: today, currentKg: kg)
            let ends = sorted.map { p in (p, pts.first { $0.day == cal.startOfDay(for: p.end()) }) }
            VStack(alignment: .leading, spacing: 8) {
                Chart {
                    ForEach(sorted) { p in
                        RectangleMark(xStart: .value("Start", p.start), xEnd: .value("End", p.end()), yStart: nil, yEnd: nil).foregroundStyle(p.kind.color.opacity(0.12))
                    }
                    ForEach(pts, id: \.day) { pt in
                        LineMark(x: .value("Day", pt.day), y: .value("Weight", unit.fromKg(pt.kg))).foregroundStyle(.primary).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round)).interpolationMethod(.linear)
                    }
                    ForEach(ends, id: \.0.id) { p, pt in
                        if let pt { PointMark(x: .value("Day", pt.day), y: .value("Weight", unit.fromKg(pt.kg))).foregroundStyle(p.kind.color).symbolSize(70)
                            .annotation(position: .top) { Text("\(Fmt.weight(pt.kg, unit))").font(.caption2.weight(.semibold)).foregroundStyle(.secondary) } }
                    }
                    RuleMark(x: .value("Today", today)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
                .frame(height: 200)
                Text("From today's trend of \(Fmt.weight(kg, unit)) \(unit.rawValue).").font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Text("Weigh in to see the projection.").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Editor

struct PhaseEditor: View {
    let phase: DietPhase?
    let existing: [DietPhase]
    let unit: WeightUnit
    let onSave: (DietPhase) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind = PhaseKind.cut
    @State private var start = Date.now
    @State private var weeks = 12
    @State private var rate = 1.0
    @State private var goalText = ""
    @State private var loaded = false

    private var built: DietPhase {
        let signed = kind == .cut ? -unit.toKg(rate) : (kind == .leanBulk ? unit.toKg(rate) : 0)
        return DietPhase(kind: kind, start: Calendar.current.startOfDay(for: start), weeks: weeks, rateKgPerWeek: signed, goalKg: parseNumber(goalText).map { unit.toKg($0) })
    }
    private var issues: [String] { PhasePlan.issues(existing + [built]).filter { $0.contains("overlaps") } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Phase", selection: $kind) { ForEach(PhaseKind.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                    DatePicker("Starts", selection: $start, displayedComponents: .date)
                    Stepper("Length: \(weeks) weeks", value: $weeks, in: 1...52)
                    if kind != .maintain {
                        Stepper(value: $rate, in: 0.1...2.0, step: 0.1) {
                            Text("Rate: \(kind == .cut ? "−" : "+")\(rate.formatted(.number.precision(.fractionLength(1)))) \(unit.rawValue)/wk")
                        }
                        HStack { Text("Target weight"); Spacer(); TextField("optional", text: $goalText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100); Text(unit.rawValue).foregroundStyle(.secondary) }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ends \(built.end().formatted(.dateTime.month(.abbreviated).day().year())). The rate is still capped at 1.0% (cut) or 0.5% (bulk) of body weight per week and never takes calories under your coach floor.")
                        ForEach(issues, id: \.self) { Text($0).foregroundStyle(.orange) }
                    }
                }
            }
            .keyboardDone()
            .navigationTitle(phase == nil ? "New Phase" : "Edit Phase").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.tint(.primary) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { var p = built; if let id = phase?.id { p.id = id }; onSave(p); dismiss() }.tint(.actionGreen).disabled(!issues.isEmpty)
                }
            }
            .onAppear(perform: load)
            .onChange(of: kind) { _, k in if loaded, phase == nil { rate = abs(unit.fromKg(k.defaultRateKgPerWeek)); rate = max(0.1, (rate * 10).rounded() / 10) } }
        }
    }

    private func load() {
        guard !loaded else { return }
        if let p = phase {
            kind = p.kind; start = p.start; weeks = p.weeks; rate = max(0.1, (abs(unit.fromKg(p.rateKgPerWeek)) * 10).rounded() / 10)
            goalText = p.goalKg.map { unit.fromKg($0).formatted(.number.precision(.fractionLength(1)).grouping(.never)) } ?? ""
        } else {
            if let last = existing.last { start = Calendar.current.date(byAdding: .day, value: 1, to: last.end()) ?? .now }
            kind = existing.last.map { $0.kind == .cut ? .maintain : ($0.kind == .maintain ? .leanBulk : .cut) } ?? .cut
            weeks = kind == .maintain ? 4 : 12
            rate = max(0.1, (abs(unit.fromKg(kind.defaultRateKgPerWeek)) * 10).rounded() / 10)
        }
        loaded = true
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Protein by body weight, a fat floor (with a cap toggle), carbs fill the rest. Presets and custom.
struct MacroSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @State private var s = StrategyStore.macros
    private var prefs = TrendPrefs()
    private var model = ExpenditureModel.shared

    private var weightKg: Double { model.snapshot.trend.last?.trendKg ?? 80 }
    private var unit: WeightUnit { prefs.unit }
    private var target: DailyTarget? { targets.baseTarget(on: .now) }
    private var preview: MacroTargets? {
        target.map { MacroSplit.compute(kcal: $0.kcal, weightKg: weightKg, settings: s, protectProtein: $0.kcal < StrategyStore.coachFloor) }
    }

    var body: some View {
        Form {
            if s.guided != nil {
                Section {
                    Label("Your guided diet setup decides the split.", systemImage: "slider.horizontal.3")
                    Button("Use the Balanced Default Instead") { s.guided = nil }
                } footer: { Text("Protein and fat minimums always apply. Redo the setup from the Plan tab.") }
            }
            Section {
                Picker("Preset", selection: $s.preset) { ForEach(MacroPreset.allCases, id: \.self) { Text($0.title).tag($0) } }
                Stepper(value: Binding(get: { s.proteinPerKg }, set: { s.proteinPerKg = $0; s.proteinGrams = nil }), in: 1.2...3.2, step: 0.1) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Protein")
                        Text(s.proteinGrams.map { "\(Int($0)) g, set by your goal plan. Change it here to go back to body weight." } ?? (unit == .lb ? "\((s.proteinPerKg * WeightUnit.kgPerLb).formatted(.number.precision(.fractionLength(2)))) g per lb of body weight"
                             : "\(s.proteinPerKg.formatted(.number.precision(.fractionLength(1)))) g per kg of body weight")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $s.fatFloorPerKg, in: 0.4...1.5, step: 0.05) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fat floor")
                        Text("\(s.fatFloorPerKg.formatted(.number.precision(.fractionLength(2)))) g per kg · about \(Int((s.fatFloorPerKg * weightKg).rounded())) g").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Toggle("Cap fat at the floor", isOn: $s.capFat)
                if s.preset == .custom && !s.capFat {
                    Stepper(value: $s.customFatPerKg, in: 0.4...2.0, step: 0.05) { Text("Custom fat: \(s.customFatPerKg.formatted(.number.precision(.fractionLength(2)))) g/kg") }
                }
            } header: { Text("Split") } footer: {
                Text("Protein is set by body weight, fat sits at the floor (or the preset's share when uncapped), and carbs fill whatever calories are left. In an aggressive cut protein is never reduced.")
            }
            if let p = preview, let t = target {
                Section("With today's \(NumFmt.grouped(t.kcal)) kcal") {
                    LabeledContent("Protein") { Text("\(NumFmt.int(p.protein)) g").foregroundStyle(Color.protein) }
                    LabeledContent("Carbs") { Text("\(NumFmt.int(p.carbs)) g").foregroundStyle(Color.carbs) }
                    LabeledContent("Fat") { Text("\(NumFmt.int(p.fat)) g").foregroundStyle(Color.fat) }
                    Button("Apply to today's targets", systemImage: "checkmark.circle") {
                        TargetWriter.write(kcal: t.kcal, macros: p, source: t.source, effectiveFrom: .now, context: context)
                    }
                }
            }
        }
        .navigationTitle("Macros").navigationBarTitleDisplayMode(.inline)
        .onChange(of: s) { _, v in StrategyStore.macros = v }
    }
}

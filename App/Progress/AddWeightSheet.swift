import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

struct AddWeightSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.weightUnit, store: SharedStore.defaults) private var unit: WeightUnit = .lb
    @AppStorage(SettingsKey.healthEnabled, store: SharedStore.defaults) private var healthOn = false
    @Query(sort: \WeightEntry.date, order: .reverse) private var recent: [WeightEntry]
    @State private var text = ""
    @State private var date = Date()
    @State private var saved = false
    @FocusState private var focused: Bool

    private var kg: Double? {
        guard let v = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let kg = unit.toKg(v)
        return (20...400).contains(kg) ? kg : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Weight", text: $text).keyboardType(.decimalPad).focused($focused)
                            .font(.system(.largeTitle, weight: .semibold))
                        Text(unit.rawValue).foregroundStyle(.secondary)
                    }
                    DatePicker("Date", selection: $date, in: ...Date.now)
                }
                if healthOn { Section { Label("Saved to Apple Health too", systemImage: "heart.fill").foregroundStyle(.pink).font(.footnote) } }
            }
            .keyboardDone()
            .navigationTitle("Log Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { save() }.disabled(kg == nil)
                }
            }
            .sensoryFeedback(.success, trigger: saved)
            .onAppear {
                if text.isEmpty, let last = recent.first { text = Fmt.weight(last.kg, unit) }
                focused = true
            }
        }
        .presentationDetents([.medium]).presentationDragIndicator(.visible)
    }

    private func save() {
        guard let kg else { return }
        let d = date, health: HealthWeightStore? = healthOn ? HealthWeightStore() : nil
        saved.toggle()
        Task {
            await WeightLog.add(kg: kg, date: d, context: context, health: health)
            await AppRefresh.weightsChanged(context)
            dismiss()
        }
    }
}

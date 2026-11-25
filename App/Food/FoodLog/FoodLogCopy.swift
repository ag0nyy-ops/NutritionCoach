import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

// MARK: copying a day or a meal

struct CopyRequest: Identifiable {
    enum Kind { case day; case meal(Meal, [LogEntry]) }
    let id = UUID()
    let kind: Kind
}

/// Pick a day: copy that day's food here (`.day`), or copy this meal to the picked day (`.meal`).
struct CopySheet: View {
    let request: CopyRequest
    let destination: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var picked = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(title, selection: $picked, displayedComponents: .date).datePickerStyle(.graphical)
            }
            .navigationTitle(navTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Copy", systemImage: "checkmark") { run() } }
            }
        }
    }

    private var title: String { if case .meal = request.kind { "Copy to" } else { "Copy from" } }
    private var navTitle: String { if case .meal(let m, _) = request.kind { "Copy \(m.name)" } else { "Copy a Day" } }

    private func run() {
        let cal = Calendar.current
        switch request.kind {
        case .day:
            let d = cal.startOfDay(for: picked)
            let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == d }))) ?? []
            FoodRepository.copy(entries, to: destination, context: context)
        case .meal(_, let entries):
            FoodRepository.copy(entries, to: picked, context: context)
        }
        dismiss()
    }
}

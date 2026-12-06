import SwiftUI
import NutritionCore
import HealthDesign

/// The cards that aren't on Summary yet.
struct AddSummaryCardSheet: View {
    let available: [SummaryCardKind]
    var onAdd: (SummaryCardKind) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if available.isEmpty {
                    ContentUnavailableView("Every Card Is On Summary", systemImage: "checkmark.circle", description: Text("Remove one in Edit mode to add it back later."))
                } else {
                    Section {
                        ForEach(available, id: \.self) { k in
                            Button { onAdd(k); dismiss() } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: k.symbol).font(.title3).frame(width: 32).foregroundStyle(.tint)
                                    VStack(alignment: .leading, spacing: 1) { Text(k.title).foregroundStyle(.primary); Text(k.subtitle).font(.footnote).foregroundStyle(.secondary) }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                                }
                            }
                            .accessibilityLabel("Add \(k.title)")
                        }
                    } footer: { Text("Activity Rings asks for activity access in Health, and only appears if Health returns data. Water & Caffeine and Steps need Health connected.") }
                }
            }
            .navigationTitle("Add Card").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) } }
        }
        .shortSheet()
        .healthAccent(.nutrition)
    }
}

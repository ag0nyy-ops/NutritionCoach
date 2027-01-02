import SwiftUI
import NutritionShared

struct TodayView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                if let s = model.snapshot?.asOf(.now), let left = s.kcalLeft() {
                    Section {
                        VStack(alignment: .leading) {
                            Text("\(Int(abs(left).rounded()))").font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.5)
                            Text(left < 0 ? "kcal over" : "kcal left").foregroundStyle(.secondary)
                        }
                        macro("Protein", s.eatenProtein, s.targetProtein)
                        macro("Carbs", s.eatenCarbs, s.targetCarbs)
                        macro("Fat", s.eatenFat, s.targetFat)
                    }
                } else {
                    Text("Open Nutrition on your iPhone to send today's numbers.").foregroundStyle(.secondary)
                }
                NavigationLink("Add Calories") { QuickAddView() }
                NavigationLink("Log Weight") { WeightView() }
            }
            .navigationTitle("Nutrition")
        }
    }

    @ViewBuilder private func macro(_ name: String, _ eaten: Double, _ target: Double?) -> some View {
        if let target { LabeledContent(name, value: "\(Int(eaten.rounded())) / \(Int(target.rounded())) g") }
    }
}

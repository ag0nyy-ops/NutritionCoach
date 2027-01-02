import SwiftUI

/// Turn the crown to set the number.
private struct CrownNumber: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.title, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
            .focusable()
            .digitalCrownRotation($value, from: range.lowerBound, through: range.upperBound, by: step,
                                  sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            .accessibilityAdjustableAction { value = min(range.upperBound, max(range.lowerBound, value + ($0 == .increment ? step : -step))) }
    }
}

struct QuickAddView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kcal = 200.0

    private var rounded: Double { (kcal / 10).rounded() * 10 }

    var body: some View {
        VStack(spacing: 12) {
            CrownNumber(value: $kcal, range: 10...3000, step: 10, text: "\(Int(rounded)) kcal")
            Button("Add") { model.quickAdd(rounded); dismiss() }.buttonStyle(.borderedProminent)
        }
        .navigationTitle("Quick Add")
    }
}

struct WeightView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var weight = 150.0
    @State private var failed = false

    private var rounded: Double { (weight * 10).rounded() / 10 }

    var body: some View {
        VStack(spacing: 12) {
            CrownNumber(value: $weight, range: 30...600, step: 0.1,
                        text: "\(rounded.formatted(.number.precision(.fractionLength(1)))) \(model.unit.rawValue)")
            Button("Save") { Task { if await model.logWeight(rounded) { dismiss() } else { failed = true } } }
                .buttonStyle(.borderedProminent)
            if failed { Text("Allow weight in Health to save.").font(.footnote).foregroundStyle(.orange) }
        }
        .navigationTitle("Weight")
        .task { if let latest = await model.latestWeight() { weight = latest } }
    }
}

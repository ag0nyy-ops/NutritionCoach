import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// Guided diet setup: five one-screen questions, then a summary with editable numbers. Skippable at any point (skip = the balanced default).
/// `onDone` gets the answers when saved, nil when skipped or closed.
struct DietSetupView: View {
    let kcal: Double?
    let weightKg: Double
    let unit: WeightUnit
    let initialGoal: DietGoal
    var onDone: (GuidedAnswers?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var answers: GuidedAnswers

    private let questions = 5

    init(kcal: Double?, weightKg: Double, unit: WeightUnit, initialGoal: DietGoal, existing: GuidedAnswers?, onDone: @escaping (GuidedAnswers?) -> Void) {
        self.kcal = kcal; self.weightKg = weightKg; self.unit = unit; self.initialGoal = initialGoal; self.onDone = onDone
        var a = existing ?? GuidedAnswers(); if existing == nil { a.goal = initialGoal }
        _answers = State(initialValue: a)
    }

    private var shownKcal: Double { kcal ?? 2000 }
    private var split: DietSplit { DietSetupRules.split(answers, kcal: shownKcal, weightKg: weightKg) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView { page.padding(20).frame(maxWidth: .infinity, alignment: .leading) }
                bottomBar
            }
            .background(Color.page)
            .navigationTitle(step < questions ? "Diet Setup" : "Your Split").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Skip") { onDone(nil); dismiss() } }
                ToolbarItem(placement: .principal) { if step < questions { progress } }
            }
        }
        .interactiveDismissDisabled(false)
        .tint(.actionGreen)
    }

    private var progress: some View {
        HStack(spacing: 6) { ForEach(0..<questions, id: \.self) { Capsule().fill($0 <= step ? Color.green : Color(.tertiarySystemFill)).frame(width: 22, height: 5) } }
            .accessibilityLabel("Question \(step + 1) of \(questions)")
    }

    // MARK: pages

    @ViewBuilder private var page: some View {
        switch step {
        case 0: question("What's your goal?", "Calories come from your plan. This only decides how they're split.") {
            options(DietGoal.allCases, selection: $answers.goal) { g in (g == .lose ? "Lose fat" : g == .gain ? "Gain muscle" : "Maintain weight", g == .lose ? "Keep muscle while the weight comes down." : g == .gain ? "A small surplus to build." : "Stay where you are.") }
        }
        case 1: question("How do you train?", "Strength training raises how much protein helps; endurance leans toward carbs.") {
            options(TrainingKind.allCases, selection: $answers.training) { t in
                switch t { case .none: ("Not really", "Little or no exercise."); case .light: ("Light or casual", "Walks, a few easy sessions."); case .strength: ("Strength training", "Weights or resistance, most weeks."); case .endurance: ("Endurance", "Running, cycling, long sessions.") }
            }
        }
        case 2: question("Would you rather eat more carbs or more fat?", "There's no wrong answer: both work. This picks the starting balance.") {
            options(CarbFatPreference.allCases, selection: $answers.carbFat) { c in
                switch c { case .moreCarbs: ("More carbs", "Rice, fruit, bread, pasta."); case .noPreference: ("No preference", "A balanced mix."); case .moreFat: ("More fat", "Nuts, oils, cheese, avocado.") }
            }
        }
        case 3: question("When do you feel fullest?", "How hunger behaves for you helps place protein and fat.") {
            options(HungerPattern.allCases, selection: $answers.hunger) { h in
                switch h { case .proteinFat: ("After protein and fat", "Eggs, meat, nuts keep me going."); case .carbs: ("After carbs", "Rice, potatoes, oats fill me up."); case .unsure: ("Not sure", "Use a balanced guess.") }
            }
        }
        case 4: question("Which staples do you eat most?", "Pick any. It nudges the fat share a little.") { staples }
        default: summary
        }
    }

    private func question<C: View>(_ title: String, _ detail: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
            content().padding(.top, 4)
        }
    }

    private func options<T: Hashable>(_ all: [T], selection: Binding<T>, text: @escaping (T) -> (String, String)) -> some View {
        VStack(spacing: 10) {
            ForEach(all, id: \.self) { o in
                let (title, sub) = text(o)
                Button { selection.wrappedValue = o } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(sub).font(.footnote).foregroundStyle(.secondary) }
                        Spacer()
                        Image(systemName: selection.wrappedValue == o ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(selection.wrappedValue == o ? Color.green : Color(.tertiaryLabel))
                    }
                    .padding(14).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(selection.wrappedValue == o ? Color.green : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection.wrappedValue == o ? .isSelected : [])
            }
        }
    }

    private var staples: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach([("Carbs", Staple.Category.carb), ("Protein", .protein), ("Fats", .fat)], id: \.0) { title, cat in
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(Staple.allCases.filter { $0.category == cat }, id: \.self) { s in
                            let on = answers.staples.contains(s)
                            Button { if on { answers.staples.remove(s) } else { answers.staples.insert(s) } } label: {
                                Text(s.rawValue.capitalized).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                                    .background(on ? Color.green.opacity(0.25) : Color.card, in: Capsule())
                                    .overlay(Capsule().strokeBorder(on ? Color.green : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
        }
    }

    // MARK: summary

    private var summary: some View {
        let s = split
        let g = Binding<Double>(get: { s.targets.protein }, set: { answers.proteinPerKgOverride = $0 / weightKg })
        let f = Binding<Double>(get: { s.targets.fat }, set: { answers.fatShareOverride = $0 * 9 / shownKcal })
        return VStack(alignment: .leading, spacing: 16) {
            Text(kcal == nil ? "An example at 2,000 kcal" : "For your \(NumFmt.grouped(shownKcal)) kcal target").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                macroRow("Protein", Color.protein, g, "\((s.proteinPerKg * (unit == .lb ? WeightUnit.kgPerLb : 1)).formatted(.number.precision(.fractionLength(2)))) g per \(unit.rawValue)")
                Divider().padding(.leading, 16)
                HStack { VStack(alignment: .leading, spacing: 1) { Text("Carbs").font(.headline).foregroundStyle(Color.carbs); Text("What's left").font(.footnote).foregroundStyle(.secondary) }; Spacer()
                    Text("\(NumFmt.int(s.targets.carbs)) g").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(Color.carbs) }
                    .padding(16)
                Divider().padding(.leading, 16)
                macroRow("Fat", Color.fat, f, "\(Int((s.fatShare * 100).rounded()))% of calories")
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            ForEach(s.notes, id: \.self) { n in Label(n.text, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary) }
            Text("Protein and fat have minimums that always apply. Change the numbers with the steppers; carbs adjust. You can redo this from the Plan tab.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func macroRow(_ name: String, _ color: Color, _ value: Binding<Double>, _ sub: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) { Text(name).font(.headline).foregroundStyle(color); Text(sub).font(.footnote).foregroundStyle(.secondary) }
            Spacer()
            Text("\(NumFmt.int(value.wrappedValue)) g").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(color).frame(minWidth: 64, alignment: .trailing)
            Stepper("\(name) grams", value: value, in: 0...600, step: 5).labelsHidden()
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    // MARK: navigation

    private var bottomBar: some View {
        HStack(spacing: 12) {
            if step > 0 { Button("Back") { withAnimation(.smooth) { step -= 1 } }.buttonStyle(.healthSecondary).fixedSize(horizontal: true, vertical: false) }
            if step < questions {
                Button { withAnimation(.smooth) { step += 1 } } label: { Text(step == questions - 1 ? "See My Split" : "Next").frame(maxWidth: .infinity) }
                    .buttonStyle(.healthPrimary)
            } else {
                Button { onDone(answers); dismiss() } label: { Text("Save").frame(maxWidth: .infinity) }
                    .buttonStyle(.healthPrimary)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
}

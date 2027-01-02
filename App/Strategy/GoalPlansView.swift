import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Named goals ("visible abs"): what it takes, how long, what you'd eat, and one button that sets the dated blocks and targets.
struct GoalPlansView: View {
    let st: StrategyState

    var body: some View {
        List(GoalPlan.all) { plan in
            NavigationLink { GoalPlanView(plan: plan, st: st) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.name).font(.headline)
                    Text(plan.about).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Goal Plans").navigationBarTitleDisplayMode(.inline)
    }
}

struct GoalPlanView: View {
    let plan: GoalPlan
    let st: StrategyState

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \BodyMetricEntry.date) private var metrics: [BodyMetricEntry]
    @Query(filter: #Predicate<Goal> { $0.isActive }) private var goals: [Goal]
    @State private var bodyFat: Double?
    @State private var share = 0.0075
    @State private var started = false

    private var unit: WeightUnit { st.unit }
    private func weight(_ kg: Double) -> String { "\(unit.fromKg(kg).formatted(.number.precision(.fractionLength(0...1)))) \(unit.rawValue)" }

    var body: some View {
        Form {
            if let profile = st.profile, let w = st.weightKg {
                Section {
                    LabeledContent("Body Fat") {
                        TextField("%", value: $bodyFat, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("plan-bodyfat")
                    }
                } footer: { Text("Your best guess is fine. The plan aims for \(Int(plan.target(for: profile.sex)))%.") }
                if let bodyFat, bodyFat > 2 {
                    result(plan.evaluate(weightKg: w, bodyFat: bodyFat, sex: profile.sex, age: Double(profile.age(on: .now))), weightKg: w)
                }
            } else {
                Section { Text("Set up your plan and add a weigh-in first, so there's a weight, age and height to work from.") }
            }
            Section("Abs Training") {
                ForEach(plan.training, id: \.self) { Text($0) }
            }
        }
        .navigationTitle(plan.name).navigationBarTitleDisplayMode(.inline)
        .onAppear { if bodyFat == nil { bodyFat = metrics.last { $0.kind == .bodyFat }?.value } }
        .alert("Plan Started", isPresented: $started) { Button("OK") { dismiss() } } message: { Text("Your targets on the Plan tab are updated.") }
        .sensoryFeedback(.success, trigger: started)
    }

    @ViewBuilder private func result(_ e: GoalPlan.Eligibility, weightKg w: Double) -> some View {
        switch e {
        case .underAge:
            Section { Text("This app doesn't set a calorie deficit under 18. Eat at maintenance, keep protein up and train your abs.") }
            maintainButton(w)
        case .alreadyThere:
            Section { Text("You're already lean enough for this. No cut needed: eat at maintenance and train your abs.") }
            maintainButton(w)
        case .cut(let t):
            Section("What It Takes") {
                LabeledContent("Goal Weight", value: weight(t.goalKg))
                LabeledContent("To Lose", value: weight(t.lossKg))
                LabeledContent("Time", value: t.weeksFast == t.weeksSlow ? "\(t.weeksFast) weeks" : "\(t.weeksFast) to \(t.weeksSlow) weeks")
                Text(t.sixtyDayRate.map { "60 days is doable at \(($0 * 100).formatted(.number.precision(.fractionLength(1))))% of your weight a week." }
                     ?? "60 days would mean losing faster than 1% a week, so it isn't offered.").font(.footnote).foregroundStyle(.secondary)
                Text("If you're really 3 points higher in body fat: goal \(weight(t.ifGuessLowKg)), at least \(t.ifGuessLowWeeks) weeks.").font(.footnote).foregroundStyle(.secondary)
                Text("This assumes everything you lose is fat, so treat it as the best case.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Pace") {
                Picker("Pace", selection: $share) {
                    Text("Slow").tag(GoalPlan.minRate); Text("Steady").tag(0.0075); Text("Fast").tag(GoalPlan.maxRate)
                }
                .pickerStyle(.segmented)
                LabeledContent("A Week", value: weight(w * share))
                if let e = st.expenditure {
                    let o = TargetPlanner.plan(expenditure: e, kind: .lose, requestedRateKgPerWeek: w * share, weightKg: w, coachFloor: st.coachFloor)
                    let m = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: plan.macros(st.macros, weightKg: w, goalKg: t.goalKg))
                    LabeledContent("Calories", value: "\(NumFmt.grouped(o.kcal)) kcal")
                    LabeledContent("Protein / Carbs / Fat", value: "\(NumFmt.int(m.protein)) / \(NumFmt.int(m.carbs)) / \(NumFmt.int(m.fat)) g")
                    if o.floorLimited { Text("Held at your calorie floor, so it'll go slower than this.").font(.footnote).foregroundStyle(.orange) }
                }
            }
            Section {
                Button("Start This Plan") { start(t, weightKg: w) }.frame(maxWidth: .infinity).accessibilityIdentifier("plan-start")
            } footer: {
                Text("Sets a cut, a \(GoalPlan.dietBreakWeeks)-week break after every \(GoalPlan.dietBreakAfterWeeks) weeks of cutting, then maintaining. The blocks have fixed dates, so if you aren't there when the cut ends, start it again. Replaces your current diet phases.")
            }
        }
    }

    private func maintainButton(_ w: Double) -> some View {
        Section {
            Button("Maintain and Train") {
                StrategyStore.phases = []
                setGoal(.maintain, startKg: w, goalKg: w, rate: 0)
                if let e = st.expenditure {
                    write(TargetPlanner.plan(expenditure: e, kind: .maintain, requestedRateKgPerWeek: 0, weightKg: w, coachFloor: st.coachFloor).kcal, w, source: "plan")
                }
                SharedStore.defaults.removeObject(forKey: SettingsKey.lastPhaseApplied)
                finish(w)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func start(_ t: GoalPlan.Timeline, weightKg w: Double) {
        let phases = plan.phases(timeline: t, weightKg: w, rate: share, start: .now)
        StrategyStore.phases = phases
        SharedStore.defaults.set(phases.last?.id.uuidString, forKey: SettingsKey.goalPlanEnd)
        StrategyStore.macros = plan.macros(StrategyStore.macros, weightKg: w, goalKg: t.goalKg)
        setGoal(.lose, startKg: w, goalKg: t.goalKg, rate: -w * share)
        SharedStore.defaults.removeObject(forKey: SettingsKey.lastPhaseApplied)
        if let e = st.expenditure, let first = phases.first {
            write(PhasePlan.outcome(for: first, expenditure: e, weightKg: w, coachFloor: st.coachFloor).kcal, w, source: "phase")
            SharedStore.defaults.set(first.id.uuidString, forKey: SettingsKey.lastPhaseApplied)
        }
        finish(w)
    }

    private func setGoal(_ kind: GoalKind, startKg: Double, goalKg: Double, rate: Double) {
        if let g = goals.first { g.kind = kind; g.startKg = startKg; g.goalKg = goalKg; g.rateKgPerWeek = rate }
        else { context.insert(Goal(kind: kind, startKg: startKg, goalKg: goalKg, rateKgPerWeek: rate)) }
    }

    private func write(_ kcal: Double, _ w: Double, source: String) {
        TargetWriter.write(kcal: kcal, macros: MacroSplit.compute(kcal: kcal, weightKg: w, settings: StrategyStore.macros), source: source, effectiveFrom: .now, context: context)
    }

    private func finish(_ w: Double) {
        StrategyStore.aggressiveStart = nil
        StrategyStore.lastTrendKg = w
        StrategyStore.onboardingDone = true
        try? context.save()
        started = true
        Task { await ExpenditureModel.shared.refresh(context) }
    }
}

/// Where each target comes from, in plain sentences.
struct WhyNumbersView: View {
    let st: StrategyState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let t = st.target {
                    Section("Calories: \(NumFmt.grouped(t.kcal))") { Text(calories) }
                    Section("Protein: \(NumFmt.int(t.protein)) g") { Text(protein(t.protein)) }
                    Section("Fat: \(NumFmt.int(t.fat)) g") { Text("Fat has a minimum your body needs for hormones. Carbs get whatever calories are left after protein and fat.") }
                    Section("Lowest Allowed: \(NumFmt.grouped(st.coachFloor)) kcal") {
                        Text(st.bmr.map { "The higher of 1,200 and 75% of what you burn at rest (about \(NumFmt.grouped($0)))." } ?? "At least 1,200.")
                    }
                } else {
                    Text("No target yet.")
                }
            }
            .navigationTitle("Why These Numbers").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var calories: String {
        guard let e = st.expenditure else { return "Set from your goal. It updates once there's enough data to estimate what you burn." }
        var s = "You burn about \(NumFmt.grouped(e)) a day. That starts as a guess from your height, weight, age and activity, then follows your own weigh-ins and food logs."
        if let o = st.outcome {
            if o.offsetKcal < -0.5 { s += " Your pace takes about \(NumFmt.grouped(-o.offsetKcal)) off that." }
            else if o.offsetKcal > 0.5 { s += " Gaining adds about \(NumFmt.grouped(o.offsetKcal)) to that." }
            else { s += " You're maintaining, so you eat about what you burn." }
        }
        return s + " It only changes when you accept a check-in, change your goal or start a new block."
    }

    private func protein(_ grams: Double) -> String {
        if st.macros.proteinGrams != nil { return "About 1 g per pound of your goal weight, so you keep muscle while losing fat." }
        guard let w = st.weightKg, w > 0 else { return "Set by your body weight." }
        return "About \((grams / (w * 2.2046)).formatted(.number.precision(.fractionLength(1)))) g per pound of body weight, which protects muscle."
    }
}

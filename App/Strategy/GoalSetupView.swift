import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// The goal setup flow: lose / maintain / gain, goal weight, a weekly rate with live arrival date and calories, and activity level.
/// Reachable from Settings and Strategy, and shown once on a fresh install.
struct GoalSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(filter: #Predicate<Goal> { $0.isActive }, sort: \Goal.startDate, order: .reverse) private var goals: [Goal]
    private var prefs = TrendPrefs()
    private var model = ExpenditureModel.shared
    /// Opened from the Plan tab's Lose / Maintain / Gain row: start on the goal step with that choice.
    private let startKind: GoalKind?
    init(startKind: GoalKind? = nil) { self.startKind = startKind }

    @State private var kind = GoalKind.lose
    @State private var goalText = ""
    @State private var rate = 1.0                              // display units per week, positive
    @State private var activity = ActivityLevel.moderate
    @State private var sex = ""
    @State private var ageText = ""
    @State private var heightCm = 0.0
    @State private var weightText = ""                         // only when there is no weigh-in yet
    @State private var loaded = false
    @State private var loadedRate = 0.0                        // what the slider showed on open, and the exact stored rate behind it
    @State private var storedRateKg = 0.0
    @State private var keepVeryActive = false
    @FocusState private var focus: Field?
    private enum Field { case goal, age, weight, height }

    private var unit: WeightUnit { prefs.unit }
    private let rows: [ActivityLevel] = [.sedentary, .light, .moderate, .active]

    // MARK: derived

    private var trendKg: Double? {
        model.snapshot.trend.last?.trendKg ?? weights.last?.kg
    }
    private var currentKg: Double? { trendKg ?? parseNumber(weightText).map { unit.toKg($0) } }
    private var goalKg: Double? { parseNumber(goalText).map { unit.toKg($0) } }
    private var age: Double? { Double(ageText).flatMap { (10...100).contains($0) ? $0 : nil } }
    private var profile: SeedProfile? {
        guard let s = BiologicalSex(rawValue: sex), let a = age, heightCm > 50 else { return nil }
        return SeedProfile(sex: s, birthDate: Date.now.addingTimeInterval(-(a + 0.5) * 365.25 * 86_400), heightCm: heightCm, activity: activity)
    }
    private var bmr: Double? {
        guard let p = profile, let w = currentKg else { return nil }
        return ExpenditureSeed.bmr(sex: p.sex, weightKg: w, heightCm: p.heightCm, age: p.age(on: .now))
    }
    private var floor: Double { StrategyLimits.coachFloor(bmr: bmr) }
    /// Your own data once it exists; otherwise the profile's starting estimate (so picking an activity level moves the preview).
    private var expenditure: Double? {
        if let r = model.latest, r.state == .adaptive, let e = r.smoothed { return e }
        guard let p = profile, let w = currentKg else { return nil }
        return ExpenditureSeed.kcal(p, weightKg: w, on: .now)
    }
    private var requestedKg: Double { unit.toKg(rate) }
    private var maxKg: Double { currentKg.map { StrategyLimits.maxRateKgPerWeek(for: kind, weightKg: $0) } ?? unit.toKg(2) }
    private var outcome: TargetOutcome? {
        guard let e = expenditure, let w = currentKg, kind != .maintain else { return nil }
        return TargetPlanner.plan(expenditure: e, kind: kind, requestedRateKgPerWeek: requestedKg, weightKg: w, coachFloor: floor)
    }
    private var goalMakesSense: Bool {
        guard kind != .maintain else { return true }
        guard let g = goalKg, let w = currentKg, (20...400).contains(g) else { return false }
        return kind == .lose ? g < w : g > w
    }
    private var arrival: Date? {
        guard kind != .maintain, let o = outcome, abs(o.effectiveRateKgPerWeek) > 0.01, goalMakesSense, let g = goalKg, let w = currentKg else { return nil }
        let weeks = abs(g - w) / abs(o.effectiveRateKgPerWeek)
        return Calendar.current.date(byAdding: .day, value: Int((weeks * 7).rounded(.up)), to: .now)
    }
    private var canContinue: Bool { profile != nil && currentKg != nil && goalMakesSense && (kind == .maintain || rate > 0) }

    // MARK: body (three short steps)

    @State private var step = 0
    private var canAdvance: Bool {
        switch step {
        case 0: profile != nil && currentKg != nil
        case 1: goalMakesSense && (kind == .maintain || rate > 0)
        default: canContinue
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch step {
                case 0: aboutSection
                case 1: goalSections
                default: activitySection
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(["About You", "Your Goal", "Activity"][step]).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == 0 { Button("Not Now") { StrategyStore.onboardingDone = true; dismiss() } }
                    else { Button("Back", systemImage: "chevron.left") { step -= 1 } }
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { focus = nil } }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    if !canAdvance, !blockedReason(forStep: step).isEmpty { Text(blockedReason(forStep: step)).font(.footnote).foregroundStyle(.orange) }
                    Button { if step < 2 { focus = nil; step += 1 } else { save() } } label: { Text(step < 2 ? "Continue" : "Start Plan").frame(maxWidth: .infinity) }
                        .buttonStyle(.healthPrimary).disabled(!canAdvance)
                    Text("Step \(step + 1) of 3").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal).padding(.bottom, 8)
            }
            .onAppear(perform: load)
            .onChange(of: kind) { _, k in clampRate(); if k == .maintain { goalText = "" } }
            .onChange(of: currentKg) { _, _ in clampRate() }
            .sensoryFeedback(.selection, trigger: step)
        }
        .interactiveDismissDisabled(step > 0)
    }

    private func blockedReason(forStep s: Int) -> String {
        switch s {
        case 0: return currentKg == nil ? "Enter your current weight." : (profile == nil ? "Add your sex, age and height." : "")
        case 1: return goalMakesSense ? "" : (kind == .lose ? "Goal weight must be below your current weight." : "Goal weight must be above your current weight.")
        default: return ""
        }
    }

    // MARK: step 1

    @ViewBuilder private var aboutSection: some View {
        Section {
            Picker("Sex", selection: $sex) {
                Text("Select").tag("")
                ForEach(BiologicalSex.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            LabeledContent("Age") { TextField("Years", text: $ageText).keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($focus, equals: .age) }
            LabeledContent("Height") { heightControl }
            if trendKg == nil {
                LabeledContent("Weight") {
                    HStack(spacing: 4) {
                        TextField("0.0", text: $weightText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focus, equals: .weight)
                        Text(unit.rawValue).foregroundStyle(.secondary)
                    }
                }
            } else {
                LabeledContent("Weight", value: "\(Fmt.weight(trendKg!, unit)) \(unit.rawValue)")
            }
        } footer: { Text("Used to set a calorie floor and a starting estimate. It stays on this iPhone.") }
    }

    // MARK: step 2

    @ViewBuilder private var goalSections: some View {
        Section {
            Picker("Goal", selection: $kind) { ForEach(GoalKind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.pickerStyle(.segmented)
        }
        // MacroFactor's order: what you want, where you want to end up, how fast, then what that means for each day
        if kind != .maintain {
            Section {
                LabeledContent("Goal Weight") {
                    HStack(spacing: 4) {
                        TextField("0.0", text: $goalText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focus, equals: .goal)
                        Text(unit.rawValue).foregroundStyle(.secondary)
                    }
                }
            } footer: { if let w = currentKg { Text("You weigh \(Fmt.weight(w, unit)) \(unit.rawValue) now.") } }
            Section { rateControl } header: { Text("Weekly Rate") }
            if let o = outcome, let w = currentKg {
                Section {
                    PlanResult(kcal: o.kcal, macros: MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: StrategyStore.macros, protectProtein: fastCut),
                               goalDate: goalMakesSense ? arrival : nil)
                    if o.floorLimited {
                        Label(CoachFmt.floorLimitedNote(kind: kind, floor: o.floor, effectiveKgPerWeek: o.effectiveRateKgPerWeek, unit: unit), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                } header: { Text("Your Plan") } footer: { Text("Calories start from an estimate and follow your own data after about two weeks of logging.") }
            }
        }
    }

    /// The rate big with a plain word for it, a slider (up to 1.5% of body weight a week for a cut), and one line when it's aggressive.
    @ViewBuilder private var rateControl: some View {
        let upper = max(unit.fromKg(maxKg), 0.2)
        VStack(alignment: .leading, spacing: 8) {
            RateHeadline(kind: kind, rate: rate, unit: unit, weightKg: currentKg)
            Slider(value: $rate, in: 0.1...upper, step: 0.1) { Text("Rate") } minimumValueLabel: { Text("Slower").font(.caption2) } maximumValueLabel: { Text("Faster").font(.caption2) }
                .tint(.actionGreen)
            if fastCut { FastCutNote() }
        }
        .padding(.vertical, 4)
    }

    /// Over 1% of body weight a week: allowed, flagged, and macros hold protein at its full g/kg.
    private var fastCut: Bool {
        guard let w = currentKg else { return false }
        return StrategyLimits.isFastCut(kind: kind, kgPerWeek: unit.toKg(rate), weightKg: w)
    }

    @ViewBuilder private var heightControl: some View {
        if unit == .lb {
            let inches = Int((heightCm / 2.54).rounded())
            HStack(spacing: 0) {
                Picker("Feet", selection: Binding(get: { heightCm > 0 ? inches / 12 : 5 }, set: { heightCm = Double($0 * 12 + (heightCm > 0 ? inches % 12 : 9)) * 2.54 })) {
                    ForEach(3...7, id: \.self) { Text("\($0) ft").tag($0) }
                }.labelsHidden()
                Picker("Inches", selection: Binding(get: { heightCm > 0 ? inches % 12 : 9 }, set: { heightCm = Double((heightCm > 0 ? inches / 12 : 5) * 12 + $0) * 2.54 })) {
                    ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                }.labelsHidden()
            }
        } else {
            HStack(spacing: 4) {
                TextField("cm", value: $heightCm, format: .number.precision(.fractionLength(0))).keyboardType(.numberPad).multilineTextAlignment(.trailing).focused($focus, equals: .height)
                Text("cm").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: step 3

    @ViewBuilder private var activitySection: some View {
        Section {
            Picker("Activity", selection: $activity) {
                ForEach(rows, id: \.self) { a in
                    VStack(alignment: .leading) { Text(a == .active ? "Very Active" : a.title.replacingOccurrences(of: "Lightly active", with: "Light").replacingOccurrences(of: "Moderately active", with: "Moderate")); Text(activitySub(a)).font(.footnote).foregroundStyle(.secondary) }.tag(a)
                }
            }
            .pickerStyle(.inline).labelsHidden()
        } footer: { Text("Only used for your first targets. After about two weeks of logging, expenditure comes from your own data.") }
        if let o = outcome, let w = currentKg {
            // the summary before Start Plan: the same card the goal step showed, now with the activity level in it
            Section("Your Plan") {
                PlanResult(kcal: o.kcal, macros: MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: StrategyStore.macros, protectProtein: fastCut), goalDate: arrival)
                LabeledContent("Rate") { Text("\(Pace.word(kind, kgPerWeek: requestedKg, weightKg: w)) · \(kind == .lose ? "−" : "+")\(rate.formatted(.number.precision(.fractionLength(1)))) \(unit.rawValue)/wk") }
                if o.floorLimited { Label("Limited by your \(NumFmt.grouped(o.floor)) kcal floor.", systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
            }
        }
    }

    private func activitySub(_ a: ActivityLevel) -> String {
        switch a { case .sedentary: "Desk job, little exercise"; case .light: "1–3 workouts a week"; case .moderate: "3–5 workouts a week"; case .active, .veryActive: "Hard training or a physical job" }
    }

    // MARK: load / save

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let g = goals.first {
            kind = g.kind
            if g.kind != .maintain { goalText = unit.fromKg(g.goalKg).formatted(.number.precision(.fractionLength(1)).grouping(.never)) }
            if abs(g.rateKgPerWeek) > 0 { rate = max(0.1, (unit.fromKg(abs(g.rateKgPerWeek)) * 10).rounded() / 10); loadedRate = rate; storedRateKg = abs(g.rateKgPerWeek) }
        } else if let w = trendKg {
            rate = max(0.1, (unit.fromKg(min(0.45, w * 0.005)) * 10).rounded() / 10)       // a gentle default: ~0.5% of body weight
        }
        if let p = EnergyProfile.load() {
            sex = p.sex.rawValue; ageText = String(Int(p.age(on: .now))); heightCm = p.heightCm; activity = p.activity == .veryActive ? .active : p.activity; keepVeryActive = p.activity == .veryActive
        } else if heightCm == 0 {
            // The pickers show 5 ft 9 in (170 cm in kg mode) until you change them: make that shown value the real one, or Continue
            // stays disabled for someone who accepts it.
            heightCm = unit == .lb ? 69 * 2.54 : 170
        }
        if let startKind {
            kind = startKind
            if profile != nil, currentKg != nil { step = 1 }
        }
        clampRate()
    }

    private func clampRate() {
        let top = (unit.fromKg(maxKg) * 10).rounded(.down) / 10
        if rate > top, top >= 0.1 { rate = top }
    }

    private func save() {
        guard let p = profile, let w = currentKg else { return }
        let d = SharedStore.defaults
        d.set(p.sex.rawValue, forKey: SettingsKey.profileSex)
        d.set(p.birthDate.timeIntervalSince1970, forKey: SettingsKey.profileBirth)
        d.set(p.heightCm, forKey: SettingsKey.profileHeightCm)
        d.set((keepVeryActive && activity == .active ? ActivityLevel.veryActive : activity).rawValue, forKey: SettingsKey.profileActivity)        // the picker has no "extreme" row; don't downgrade it unseen
        if trendKg == nil { context.insert(WeightEntry(date: .now, kg: w)) }

        let signed: Double = kind == .maintain ? 0 : (kind == .lose ? -1 : 1) * min(StrategyLimits.rateKgToSave(requestedShown: rate, loadedShown: loadedRate, storedKgPerWeek: storedRateKg, unit: unit), maxKg)
        let goalWeight = kind == .maintain ? w : (goalKg ?? w)
        if let g = goals.first { g.kind = kind; g.goalKg = goalWeight; g.rateKgPerWeek = signed; g.isActive = true }
        else { context.insert(Goal(kind: kind, startKg: w, goalKg: goalWeight, rateKgPerWeek: signed)) }
        try? context.save()

        // starting targets: expenditure ± the rate's offset, floors and caps applied, macros by body weight
        if let e = expenditure {
            let o = TargetPlanner.plan(expenditure: e, kind: kind, requestedRateKgPerWeek: abs(signed), weightKg: w, coachFloor: floor)
            let fast = StrategyLimits.isFastCut(kind: kind, kgPerWeek: abs(signed), weightKg: w)
            let macros = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: StrategyStore.macros, protectProtein: fast)
            TargetWriter.write(kcal: o.kcal, macros: macros, source: "plan", effectiveFrom: .now, context: context)
            StrategyStore.aggressiveStart = nil
            StrategyStore.lastTrendKg = w
        }
        StrategyStore.onboardingDone = true
        Task { await ExpenditureModel.shared.refresh(context); dismiss() }
    }
}

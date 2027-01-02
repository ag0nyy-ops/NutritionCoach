import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

enum StrategyRoute: Hashable { case history, phases, macros, expenditure, trainingDays, checkIn, advanced, rate, more, plans }

/// The Plan tab: one List, three sections and one row. Today (the target, read-only), Goal (Lose / Maintain / Gain and the rate screen), Weekly check-in
/// (Accept and Adjust, or when the next one is), and More (everything else, one level down). UI only: the numbers come from `StrategyState` /
/// `PlanResolver`, and a goal change writes the target through the same planner and `TargetWriter` as before.
struct StrategyView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Goal> { $0.isActive }, sort: \Goal.startDate, order: .reverse) private var goals: [Goal]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @Query(sort: \CheckIn.date, order: .reverse) private var checkIns: [CheckIn]
    @Query private var entries: [LogEntry]
    @Query private var weights: [WeightEntry]
    @Query private var statuses: [DayStatus]
    private var model = ExpenditureModel.shared
    @State private var path: [StrategyRoute] = []
    @State private var showGoal = false
    @State private var goalPick: GoalKind?          // the goal type tapped on the first screen, handed to the goal sheet
    @State private var showTweak = false
    @State private var showWhy = false
    @State private var showWalkthrough = false
    /// This week's check-in was answered from the Plan screen in this visit: keep its Undo in sight.
    @State private var answeredHere = false
    @State private var showSettings = false
    /// A goal type picked on the first screen that still needs a goal weight (Lose or Gain from a goal with none on that side of your weight).
    @State private var pendingKind: GoalKind?
    @State private var goalWeightText = ""
    /// Set when the goal was just changed here: the check-in refresh that follows may update this week's waiting check-in but never creates one.
    @State private var goalJustChanged = false
    @FocusState private var goalWeightFocused: Bool
    @State private var showDietSetup = false
    @State private var macrosVersion = 0          // the macro rules live in UserDefaults, which the view doesn't observe: bump this to re-read them
    @State private var rate = 1.0
    @State private var schedule = StrategyStore.schedule
    @State private var weekday = StrategyStore.checkInWeekday
    @State private var phases = StrategyStore.phases

    private var st: StrategyState { _ = macrosVersion; return StrategyState.make(goal: goals.first, targets: targets, snapshot: model.snapshot) }
    private var unit: WeightUnit { st.unit }
    /// Anything that changes the slider's number or the estimate: the unit and the plan (goal rate, active phase) are part of it,
    /// so the slider is rebuilt from the stored kg rate instead of keeping a number typed in the old unit.
    private var key: String {
        "\(entries.count)-\(weights.count)-\(statuses.filter(\.isComplete).count)-\(targets.count)-\(goals.first?.rateKgPerWeek ?? 0)-\(goals.first?.kind.rawValue ?? "")-\(TrendSettings.unit.rawValue)-\(PhasePlan.active(phases, on: .now)?.id.uuidString ?? "")"
    }
    private var latestDay: Date { StrategyStore.latestCheckInDay(today: .now) }
    private var thisWeek: CheckIn? { checkIns.first { $0.date >= latestDay } }

    var body: some View {
        NavigationStack(path: $path) {
            let st = st
            List {
                if st.target == nil && st.expenditure == nil {
                    setupSection
                } else {
                    if st.aggressive.isOn {
                        // the safety notice sits above everything, like Health's alerts, instead of as small footer text under the target
                        Section { AggressiveBanner(status: st.aggressive, floor: st.coachFloor) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    todaySection(st)
                    goalSection(st)
                    checkInSection(st)
                }
                Section {
                    NavigationLink(value: StrategyRoute.more) { Label("More", systemImage: "ellipsis.circle") }.accessibilityIdentifier("plan-more")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Plan")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Profile and settings", systemImage: "person.crop.circle") { showSettings = true }.tint(.primary).accessibilityIdentifier("plan-settings")
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: { Task { await model.refresh(context) } }) { SettingsView().tallSheet() }
            .sheet(isPresented: $showDietSetup) {
                DietSetupView(kcal: st.target?.kcal, weightKg: st.weightKg ?? 80, unit: unit, initialGoal: DietGoal(rawValue: goals.first?.kind.rawValue ?? "") ?? .maintain, existing: StrategyStore.macros.guided) { result in finishDietSetup(result, st) }
                    .tallSheet()
            }
            .onAppear { offerDietSetupOnce() }
            .onChange(of: path) { _, p in if p.contains(.phases) || p.contains(.macros) { offerDietSetupOnce() } }
            .navigationDestination(for: StrategyRoute.self) { r in
                switch r {
                case .history: CheckInHistoryView()
                case .phases: PhasesView()
                case .macros: MacroSettingsView()
                case .expenditure: ExpenditureScreen()
                case .trainingDays: TrainingDaysView(schedule: $schedule)
                case .checkIn: checkInScreen(self.st)
                case .advanced: advancedScreen(self.st)
                case .rate: rateScreen(self.st)
                case .more: moreScreen(self.st)
                case .plans: GoalPlansView(st: self.st)
                }
            }
            .sheet(isPresented: $showGoal, onDismiss: { goalPick = nil; Task { await model.refresh(context) } }) { GoalSetupView(startKind: goalPick).tallSheet() }
            .sheet(isPresented: $showTweak) { tweakSheet(st) }
            .sheet(isPresented: $showWhy) { WhyNumbersView(st: st).tallSheet() }
            .sheet(isPresented: $showWalkthrough) {
                if let c = thisWeek, let p = proposal {
                    let change = TrendWeight.change(model.snapshot.trend, days: 7)?.kg
                    CheckInWalkthrough(proposal: p, checkIn: c, trendChange: change.map { Fmt.signedWeight($0, unit) } ?? "Not enough weigh-ins",
                                       accept: { answeredHere = true; accept(c, p, st) }, keep: { answeredHere = true; keep(c) },
                                       tweak: { answeredHere = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showTweak = true } })
                        .tallSheet()
                }
            }
            .sensoryFeedback(.success, trigger: thisWeek?.accepted)
            .task(id: key) {
                await model.refresh(context); ensureCheckIn(create: !goalJustChanged); goalJustChanged = false; loadRate()
                #if DEBUG
                if DebugLaunch.flag("printStrategy") { print(debugSummary()) }
                #endif
            }
            .task(id: scenePhase) { if scenePhase == .active { phases = StrategyStore.phases } }
            #if DEBUG
            .task {
                if let r = UserDefaults.standard.string(forKey: "strategyRoute") {
                    try? await Task.sleep(for: .seconds(1))
                    switch r { case "phases": path = [.phases]; case "macros": path = [.macros]; case "history": path = [.history]; case "goal": showGoal = true; case "tweak": showTweak = true; case "checkin": path = [.checkIn]; case "advanced": path = [.advanced]; case "rate": path = [.rate]; case "more": path = [.more]; default: break }
                }
            }
            #endif
        }
    }

    #if DEBUG
    /// `-printStrategy YES`: one console dump of the plan, targets, floor and this week's check-in, for checking against real data.
    private func debugSummary() -> String {
        let st = st
        var out = ["STRATEGY plan=\(String(describing: st.plan?.kind)) rate=\(st.rateText) goalKg=\(st.plan?.goalKg.map { String(format: "%.1f", $0) } ?? "nil") weightKg=\(st.weightKg.map { String(format: "%.1f", $0) } ?? "nil") profile=\(st.profile != nil)"]
        out.append("STRATEGY floor=\(Int(st.coachFloor)) bmr=\(st.bmr.map { String(Int($0)) } ?? "nil") expenditure=\(st.expenditure.map { String(Int($0)) } ?? "nil") target=\(st.target.map { "\(Int($0.kcal)) kcal P\(Int($0.protein)) C\(Int($0.carbs)) F\(Int($0.fat)) src=\($0.source)" } ?? "nil") aggressive=\(st.aggressive)")
        if let o = st.outcome { out.append("STRATEGY planOutcome kcal=\(Int(o.kcal)) offset=\(Int(o.offsetKcal)) effRateKg=\(String(format: "%.2f", o.effectiveRateKgPerWeek)) capped=\(o.rateCapped) floorLimited=\(o.floorLimited)") }
        if let input = st.checkInInput(snapshot: model.snapshot) { let p = CheckInEngine.propose(input); out.append("STRATEGY checkIn action=\(p.action) new=\(Int(p.newKcal)) delta=\(Int(p.deltaKcal)) flags=\(p.flags.map(\.rawValue)) headline=\(p.headline)"); p.reasons.forEach { out.append("STRATEGY   - \($0)") } }
        else { out.append("STRATEGY checkIn none (needs a goal/plan and a target)") }
        return out.joined(separator: "\n")
    }
    #endif

    private var setupSection: some View {
        Section {
            ContentUnavailableView {
                Label("Set up your plan", systemImage: "target")
            } description: {
                Text("Choose a goal and a weekly rate. Your calories follow from how much you burn.")
            } actions: {
                Button("Get started") { showGoal = true }.buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("plan-get-started")
            }
            .listRowBackground(Color.clear)
        }
    }

    // MARK: goal progress

    @ViewBuilder private func goalProgress(_ st: StrategyState) -> some View {
        if let g = goals.first, g.kind != .maintain, st.weightKg != nil {
            Section("Goal Progress") {
                goalProgressRow(st)
                Text(TrendInsights.sentence(points: model.snapshot.trend, goal: (kind: g.kind, kg: g.goalKg), unit: unit, now: .now)).font(.subheadline)
            }
        }
    }

    // MARK: weekly check-in

    private var proposal: CheckInProposal? {
        guard let json = thisWeek?.proposalJSON, !json.isEmpty, let d = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CheckInProposal.self, from: d)
    }

    @ViewBuilder private func checkInSections(_ st: StrategyState) -> some View {
        if let c = thisWeek, let p = proposal {
            let trend = model.snapshot.trend
            let change = TrendWeight.change(trend, days: 7)?.kg ?? 0          // the same 7-day figure Summary shows
            let tag: (String, Color) = p.flags.contains(.trendTooFast) ? ("faster than plan", .orange) : p.flags.contains(.trendTooSlow) ? ("slower than plan", .orange) : ("on plan", .green)
            let d = Int(c.newExpenditure.rounded()) - Int(c.oldExpenditure.rounded())
            let n = (model.latest?.rows.suffix(7).filter { $0.verdict.isComplete }.count) ?? 0
            Section {
                LabeledContent("Expenditure") {
                    Text("\(NumFmt.grouped(c.oldExpenditure)) → \(NumFmt.grouped(c.newExpenditure)) (\(d >= 0 ? "+" : "−")\(abs(d)))").monospacedDigit()
                }
                LabeledContent("Trend, 7 Days") { Text("\(Fmt.signedWeight(change, unit)) · ").foregroundStyle(.secondary) + Text(tag.0).foregroundStyle(tag.1) }
                LabeledContent("Days Logged") { Text("\(n) of 7").foregroundStyle(.secondary) }
                Text(p.headline)
                if c.accepted == nil { actions(c, p, st) } else { doneRow(c, p) }
                if !p.reasons.isEmpty {
                    DisclosureGroup("Why") {
                        ForEach(p.reasons, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            } header: {
                HStack { Text("Weekly Check-in"); Spacer(); Text(latestDay.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) }
            }
        } else {
            Section("Weekly Check-in") {
                Text(model.loaded ? "Your first check-in appears here once there's enough data." : "Working it out…").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func actions(_ c: CheckIn, _ p: CheckInProposal, _ st: StrategyState) -> some View {
        switch p.action {
        case .adjust:
            primaryAction("Accept New Targets", tint: .actionGreen) { accept(c, p, st) }
            secondaryRow(c, tweak: true)
        case .keep:
            secondaryRow(c, tweak: true)
        case .returnToFloor, .dietBreak:
            primaryAction("Return to \(NumFmt.grouped(p.newKcal)) kcal", tint: .actionOrange) { accept(c, p, st) }
            if let k = p.dietBreakKcal, let days = p.dietBreakDays {
                Button { dietBreak(c, p, st, kcal: k, days: days) } label: { Text("Diet Break: \(days) Days at \(NumFmt.grouped(k)) kcal").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered).controlSize(.large).tint(.primary)
            }
            secondaryRow(c, tweak: false)
        }
    }

    /// The one prominent action of the check-in.
    private func primaryAction(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44) }
            .buttonStyle(.borderedProminent).tint(tint).controlSize(.large)
    }

    /// "Keep" and "Tweak…" as real bordered buttons (not bare green words in a list), side by side, stacked at large text sizes.
    private func secondaryRow(_ c: CheckIn, tweak: Bool) -> some View {
        let keepButton = Button { keep(c) } label: { Text("Keep Current").frame(maxWidth: .infinity) }.accessibilityLabel("Keep current targets")
        let tweakButton = Button { showTweak = true } label: { Text("Tweak…").frame(maxWidth: .infinity) }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { keepButton; if tweak { tweakButton } }
            VStack(spacing: 10) { keepButton; if tweak { tweakButton } }
        }
        .buttonStyle(.bordered).controlSize(.large).tint(.primary)
    }

    private func doneRow(_ c: CheckIn, _ p: CheckInProposal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(c.accepted == true ? "Targets updated" : "Keeping current targets", systemImage: c.accepted == true ? "checkmark.circle.fill" : "minus.circle.fill")
                .symbolEffect(.bounce, value: c.accepted)
                .foregroundStyle(c.accepted == true ? .green : .secondary)
            Button { undo(c) } label: { Text("Undo").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large).accessibilityIdentifier("plan-checkin-undo")
        }
    }

    // MARK: check-in plumbing

    private func ensureCheckIn(create: Bool = true) {
        let st = st
        guard let input = st.checkInInput(snapshot: model.snapshot) else { return }
        let p = CheckInEngine.propose(input)
        guard let data = try? JSONEncoder().encode(p), let json = String(data: data, encoding: .utf8) else { return }
        if let c = thisWeek {
            guard c.accepted == nil else { return }
            c.oldExpenditure = input.previousExpenditure ?? input.expenditure; c.newExpenditure = input.expenditure
            c.oldKcal = input.currentKcal; c.newKcal = p.newKcal; c.trendKg = input.weightKg; c.proposalJSON = json
        } else if model.loaded, create {
            let c = CheckIn(date: latestDay, oldExpenditure: input.previousExpenditure ?? input.expenditure, newExpenditure: input.expenditure,
                            oldKcal: input.currentKcal, newKcal: p.newKcal, trendKg: input.weightKg)
            c.proposalJSON = json
            context.insert(c)
        }
        try? context.save()
    }

    /// Apply a check-in's targets; `CheckInApply` remembers what it replaced so Undo can put everything back exactly.
    private func applyTarget(_ c: CheckIn, kcal: Double, macros: MacroTargets, source: String, typed: Bool) {
        CheckInApply.apply(c, kcal: kcal, macros: macros, source: source, typed: typed, coachFloor: st.coachFloor, old: targets.baseTarget(on: .now), context: context)
    }

    private func accept(_ c: CheckIn, _ p: CheckInProposal, _ st: StrategyState) {
        applyTarget(c, kcal: p.newKcal, macros: p.macros, source: "checkin", typed: false)
    }

    private func keep(_ c: CheckIn) { c.accepted = false; try? context.save() }

    private func dietBreak(_ c: CheckIn, _ p: CheckInProposal, _ st: StrategyState, kcal: Double, days: Int) {
        let w = st.weightKg ?? 80
        // after the break, back at the coach floor (never auto-extended, never an aggressive number)
        CheckInApply.dietBreak(c, kcal: kcal, macros: MacroSplit.compute(kcal: kcal, weightKg: w, settings: st.macros), days: days, returnKcal: st.coachFloor,
                               returnMacros: MacroSplit.compute(kcal: st.coachFloor, weightKg: w, settings: st.macros), coachFloor: st.coachFloor,
                               old: targets.baseTarget(on: .now), context: context)
    }

    private func undo(_ c: CheckIn) { CheckInApply.undo(c, coachFloor: st.coachFloor, context: context) }

    @ViewBuilder private func tweakSheet(_ st: StrategyState) -> some View {
        if let p = proposal, let c = thisWeek {
            TweakTargetsSheet(kcal: p.newKcal, macros: p.macros, weightKg: st.weightKg ?? 80, settings: st.macros, coachFloor: st.coachFloor, aggressive: st.aggressive.isOn) { kcal, m in
                applyTarget(c, kcal: kcal, macros: m, source: "manual", typed: true)
            }
            .shortSheet()
        }
    }

    // MARK: targets

    private func targetsSection(_ st: StrategyState) -> some View {
        let t = st.target
        let prev = t.flatMap { cur in targets.last { $0.effectiveFrom < cur.effectiveFrom } }
        func delta(_ now: Double?, _ before: Double?, suffix: String) -> String {
            guard let now, let before, abs(now - before) >= 0.5 else { return "" }
            let d = Int((now - before).rounded()); return "\(d > 0 ? "+" : "−")\(abs(d))\(suffix)"
        }
        let perLb = st.macros.proteinPerKg * WeightUnit.kgPerLb
        let proteinSub = st.macros.proteinGrams != nil ? "goal plan" : unit == .lb ? "\(perLb.formatted(.number.precision(.fractionLength(1)))) g/lb" : "\(st.macros.proteinPerKg.formatted(.number.precision(.fractionLength(1)))) g/kg"
        return Section {
            targetRow("Calories", t.map { "\(NumFmt.grouped($0.kcal)) kcal" } ?? "—", delta(t?.kcal, prev?.kcal, suffix: ""), .calories)
            targetRow("Protein", t.map { "\(NumFmt.int($0.protein)) g" } ?? "—", proteinSub, .protein)
            targetRow("Carbs", t.map { "\(NumFmt.int($0.carbs)) g" } ?? "—", delta(t?.carbs, prev?.carbs, suffix: " g"), .carbs)
            targetRow("Fat", t.map { "\(NumFmt.int($0.fat)) g" } ?? "—", st.macros.capFat ? "capped" : st.macros.preset.title.lowercased(), .fat)
        } header: { Text("Daily Targets") } footer: {
            if schedule.kind == .training, let t {
                let days = Calendar.current.shortWeekdaySymbols
                let hi = schedule.kcal(base: t.kcal, weekday: schedule.trainingWeekdays.first ?? 2, floor: st.coachFloor)
                let lo = schedule.kcal(base: t.kcal, weekday: (1...7).first { !schedule.trainingWeekdays.contains($0) } ?? 1, floor: st.coachFloor)
                Text("Training days (\(schedule.trainingWeekdays.sorted().map { days[$0 - 1] }.joined(separator: ", "))): \(NumFmt.grouped(hi)) kcal. Other days: \(NumFmt.grouped(lo)).")
            }
        }
    }

    private func targetRow(_ label: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 0) {
                Text(value).font(.headline).foregroundStyle(color).monospacedDigit().rolling(value)
                if !sub.isEmpty { Text(sub).font(.caption).foregroundStyle(.secondary) }
            }
        } label: { Text(label) }
    }

    // MARK: program

    private func loadRate() {
        guard let p = st.plan else { return }
        rate = max(0.1, (unit.fromKg(abs(p.rateKgPerWeek)) * 10).rounded() / 10)
    }

    /// First time on the Plan tab with no program chosen (or when starting to choose one): offer the guided diet setup as a sheet, once.
    /// The state is recorded when it is shown, so closing, skipping or finishing all mean it never presents itself again.
    private func offerDietSetupOnce() {
        #if DEBUG
        if DebugLaunch.flag("dietSetupReset") { StrategyStore.dietSetupState = nil; var m = StrategyStore.macros; m.guided = nil; StrategyStore.macros = m; UserDefaults.standard.set(false, forKey: "dietSetupReset") }
        #endif
        guard StrategyStore.shouldOfferDietSetup else { return }
        StrategyStore.dietSetupState = "shown"
        showDietSetup = true
    }

    /// Saved: the macro rules become the guided ones and today's target is re-split (calories untouched). Skipped: nothing changes (the balanced default).
    private func finishDietSetup(_ answers: GuidedAnswers?, _ st: StrategyState) {
        guard let answers else { return }
        var m = StrategyStore.macros; m.guided = answers; StrategyStore.macros = m
        StrategyStore.dietSetupState = "completed"
        macrosVersion += 1
        if let t = st.target {
            TargetWriter.write(kcal: t.kcal, macros: MacroSplit.compute(kcal: t.kcal, weightKg: st.weightKg ?? 80, settings: m), source: t.source, effectiveFrom: .now, context: context)
        }
    }

    // MARK: the Plan screen

    /// Today: the target in force, read-only (the stored target, which the goal and the check-ins write; nothing is edited here).
    /// Laid out like a Health summary: a tinted category label, the number in rounded type with its unit in gray, then the macros.
    @ViewBuilder private func todaySection(_ st: StrategyState) -> some View {
        let t = st.target
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Label("Calories", systemImage: "flame.fill").font(Theme.Typography.category).foregroundStyle(Color.calories)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(t.map { NumFmt.grouped($0.kcal) } ?? "—").font(Theme.Typography.metricHero).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .rolling(t?.kcal ?? 0)
                    Text("kcal").font(.system(.title3, design: .rounded, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Daily target, \(t.map { NumFmt.grouped($0.kcal) } ?? "not set") kcal")
            .accessibilityIdentifier("plan-daily-target")
            if let t {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        macroColumn("Protein", t.protein, .protein); macroColumn("Carbs", t.carbs, .carbs); macroColumn("Fat", t.fat, .fat)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        macroRow("Protein", t.protein, .protein); macroRow("Carbs", t.carbs, .carbs); macroRow("Fat", t.fat, .fat)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityIdentifier("plan-macros")
                Button("Why These Numbers?", systemImage: "questionmark.circle") { showWhy = true }.accessibilityIdentifier("plan-why")
            }
        } header: { Text("Today") }
    }

    private func macroColumn(_ name: String, _ grams: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Theme.Typography.category).foregroundStyle(color).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(NumFmt.int(grams)).font(Theme.Typography.metricMedium).monospacedDigit()
                Text("g").font(Theme.Typography.unit).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)          // a column that cannot stay on one line does not fit: the rows below take over
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func macroRow(_ name: String, _ grams: Double, _ color: Color) -> some View {
        LabeledContent {
            Text("\(NumFmt.int(grams)) g").font(Theme.Typography.metricSmall).monospacedDigit()
        } label: {
            HStack(spacing: 8) { Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true); Text(name) }
        }
    }

    /// Goal: Lose / Maintain / Gain, and the rate. A segmented control changes the goal in place and writes today's target at once, through the same
    /// planner and writer the goal setup used (the rate cap and coach floor apply). Maintain needs nothing more; Lose or Gain keep the goal weight you
    /// already have when it is on the right side of your weight, otherwise the rate screen asks for one (a goal that makes no sense would tell the
    /// check-in your goal is already reached). Weekly check-ins stay for adjustments.
    @ViewBuilder private func goalSection(_ st: StrategyState) -> some View {
        let current = goals.first?.kind ?? .maintain
        Section {
            Picker("Goal", selection: Binding(get: { current }, set: { selectGoal($0, st) })) {
                Text("Lose").tag(GoalKind.lose); Text("Maintain").tag(GoalKind.maintain); Text("Gain").tag(GoalKind.gain)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("plan-goal-picker")
            NavigationLink(value: StrategyRoute.rate) { LabeledContent("Rate", value: rateValue(st)) }.accessibilityIdentifier("plan-rate-row")
            goalProgressRow(st)
            NavigationLink(value: StrategyRoute.plans) { Label("Goal Plans", systemImage: "flag.checkered") }.accessibilityIdentifier("plan-goal-plans")
        } header: { Text("Goal") } footer: {
            if let caption = goalCaption(st) { Text(caption) }
        }
    }

    /// The rate the way the rate screen shows it ("Steady · −0.5 lb/wk"), so the two screens never disagree on units. A diet phase's rate wins.
    private func rateValue(_ st: StrategyState) -> String {
        guard let p = st.plan else { return "Not Set" }
        if p.kind == .maintain { return "Holding" }
        let signed = p.phase?.rateKgPerWeek ?? p.rateKgPerWeek
        return "\(paceWord(p.kind, kgPerWeek: abs(signed), st)) · \(Fmt.rate(signed, unit))"
    }

    /// Progress toward the goal weight, Health style: the share in big rounded type, a bar, and Start / Now / Goal under it.
    @ViewBuilder private func goalProgressRow(_ st: StrategyState) -> some View {
        if let g = goals.first, g.kind != .maintain, let w = st.weightKg {
            let span = abs(g.startKg - g.goalKg)
            let moved = g.kind == .lose ? g.startKg - w : w - g.startKg
            let frac = span > 0 ? min(1, max(0, moved / span)) : 0
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(Int((frac * 100).rounded()))").font(Theme.Typography.metricLarge).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
                    Text("%").font(Theme.Typography.unit).foregroundStyle(.secondary)
                    Text("to \(Fmt.weight(g.goalKg, unit)) \(unit.rawValue)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).padding(.leading, 4)
                }
                ProgressView(value: frac).tint(Color.actionGreen).accessibilityHidden(true)          // the percentage above says the same
                HStack {
                    progressEnd("Start", g.startKg, .leading); Spacer(); progressEnd("Now", w, .center); Spacer(); progressEnd("Goal", g.goalKg, .trailing)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("plan-goal-progress")
        }
    }

    private func progressEnd(_ title: String, _ kg: Double, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Fmt.weight(kg, unit)).font(.system(.subheadline, design: .rounded, weight: .semibold)).monospacedDigit()
        }
    }

    private func goalWeightValid(_ k: GoalKind, _ weightKg: Double) -> Bool {
        guard let g = parseNumber(goalWeightText).map({ unit.toKg($0) }), (20...400).contains(g) else { return false }
        return k == .lose ? g < weightKg : g > weightKg
    }

    private func selectGoal(_ k: GoalKind, _ st: StrategyState) {
        let current = goals.first?.kind ?? .maintain
        guard k != current else { return }
        guard let w = st.weightKg else { goalPick = k; showGoal = true; return }              // no weight yet: the setup sheet asks for it
        if k == .maintain { applyGoal(.maintain, goalKg: w, weightKg: w); return }
        if let g = goals.first, g.kind != .maintain, (k == .lose ? g.goalKg < w : g.goalKg > w), (20...400).contains(g.goalKg) {
            applyGoal(k, goalKg: g.goalKg, weightKg: w); return                               // the goal weight you already had still makes sense
        }
        goalWeightText = ""; pendingKind = k; path.append(.rate)                              // needs a goal weight: the rate screen asks
    }

    private func commitPendingGoal(_ k: GoalKind, _ w: Double) {
        guard let g = parseNumber(goalWeightText).map({ unit.toKg($0) }), goalWeightValid(k, w) else { return }
        applyGoal(k, goalKg: g, weightKg: w)
        if path.last == .rate { path.removeLast() }
    }

    /// Writes the goal: a new start (today's trend weight), the goal weight, and a rate that keeps the one you had (or the gentle ~0.5% a week
    /// the setup flow proposes), under the same weekly cap the slider uses.
    private func applyGoal(_ k: GoalKind, goalKg: Double, weightKg w: Double) {
        let had = abs(goals.first?.rateKgPerWeek ?? 0)
        let wanted = had > 0 ? had : unit.toKg((unit.fromKg(min(0.45, w * 0.005)) * 10).rounded() / 10)
        let capped = min(wanted, StrategyLimits.maxRateKgPerWeek(for: k, weightKg: w))
        let signed = k == .maintain ? 0 : (k == .lose ? -1 : 1) * max(unit.toKg(0.1), capped)
        if let g = goals.first { g.kind = k; g.startKg = w; g.goalKg = goalKg; g.rateKgPerWeek = signed; g.isActive = true }
        else { context.insert(Goal(kind: k, startKg: w, goalKg: goalKg, rateKgPerWeek: signed)) }
        try? context.save()
        // the new plan's target, exactly as the goal setup wrote it: the planner applies the rate cap and the coach floor, macros are split by body weight
        goalJustChanged = true
        let fresh = StrategyState.make(goal: goals.first, targets: targets, snapshot: model.snapshot)
        let expenditure = fresh.expenditure ?? fresh.profile.map { ExpenditureSeed.kcal($0, weightKg: w, on: .now) }
        if let e = expenditure {
            let o = fresh.outcome ?? TargetPlanner.plan(expenditure: e, kind: k, requestedRateKgPerWeek: abs(signed), weightKg: w, coachFloor: fresh.coachFloor)
            let macros = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: StrategyStore.macros)
            TargetWriter.write(kcal: o.kcal, macros: macros, source: "plan", effectiveFrom: .now, context: context)
            StrategyStore.aggressiveStart = nil
            StrategyStore.lastTrendKg = w
        }
        pendingKind = nil; goalWeightText = ""
        loadRate()
    }

    /// The goal's footer, only when the progress row has nothing to show (the row already carries the numbers).
    private func goalCaption(_ st: StrategyState) -> String? {
        guard let g = goals.first else { return "No goal set yet." }
        if g.kind == .maintain { return "Holding your weight. Choose Lose or Gain to set a goal weight." }
        return st.weightKg == nil ? "Log a weight to see your progress." : nil
    }

    /// Weekly check-in: what is suggested and Accept / Adjust while one waits; otherwise when the next one is. "Details" opens the numbers behind
    /// it (what changed, the diet-break option, the history), which used to be two levels down under More.
    @ViewBuilder private func checkInSection(_ st: StrategyState) -> some View {
        Section {
            if let c = thisWeek, let p = proposal, c.accepted == nil {
                suggestionRow(p)
                Button { showWalkthrough = true } label: { Label("Walk Through My Week", systemImage: "list.number") }.accessibilityIdentifier("plan-checkin-walkthrough")
                checkInButtons(c, p, st)
                NavigationLink(value: StrategyRoute.checkIn) { Text("Details") }.accessibilityIdentifier("plan-checkin-details")
            } else {
                if let c = thisWeek, let p = proposal, c.accepted != nil, answeredHere { doneRow(c, p) }
                if thisWeek == nil && checkIns.isEmpty {
                    Text(model.loaded ? "Your first check-in appears here once there's a week of data." : "Working it out…")
                        .foregroundStyle(.secondary).accessibilityIdentifier("plan-checkin-next")
                } else {
                    LabeledContent("Next Check-in", value: nextCheckInDay).accessibilityIdentifier("plan-checkin-next")
                }
            }
        } header: { Text("Weekly Check-in") }
    }

    /// "Suggested 2,350 kcal −150": the number in rounded type with its unit in gray, the change beside it.
    private func suggestionRow(_ p: CheckInProposal) -> some View {
        let delta = Int(p.deltaKcal.rounded())
        return VStack(alignment: .leading, spacing: 2) {
            Text(p.action == .keep ? "Suggested: Keep" : "Suggested").font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(NumFmt.grouped(p.newKcal)).font(Theme.Typography.metricLarge).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                if delta != 0 {
                    Text("\(delta > 0 ? "+" : "−")\(abs(delta))").font(.system(.subheadline, design: .rounded, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.secondary).padding(.leading, 4)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(suggestion(p))
        .accessibilityIdentifier("plan-checkin-suggestion")
    }

    /// The spoken (and tested) form of the suggestion: "Suggested: 2,350 kcal (−150)".
    private func suggestion(_ p: CheckInProposal) -> String {
        let delta = Int(p.deltaKcal.rounded())
        let change = delta == 0 ? "" : " (\(delta > 0 ? "+" : "−")\(abs(delta)))"
        switch p.action {
        case .keep: return "Suggested: keep \(NumFmt.grouped(p.newKcal)) kcal"
        case .adjust: return "Suggested: \(NumFmt.grouped(p.newKcal)) kcal\(change)"
        case .returnToFloor, .dietBreak: return "Suggested: return to \(NumFmt.grouped(p.newKcal)) kcal\(change)"
        }
    }

    /// Accept (prominent) and Adjust (bordered): same size, equal widths, side by side, stacked at accessibility text sizes.
    private func checkInButtons(_ c: CheckIn, _ p: CheckInProposal, _ st: StrategyState) -> some View {
        let accept = Button { answeredHere = true; if p.action == .keep { keep(c) } else { accept(c, p, st) } } label: { Text("Accept").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).accessibilityIdentifier("plan-checkin-accept")
        let adjust = Button { answeredHere = true; showTweak = true } label: { Text("Adjust").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).accessibilityIdentifier("plan-checkin-adjust")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { accept; adjust }
            VStack(spacing: 12) { accept; adjust }
        }
        .controlSize(.large)
    }

    /// The date of the next check-in ("Monday, Dec 7").
    private var nextCheckInDay: String {
        let next = Calendar.current.date(byAdding: .day, value: 7, to: latestDay) ?? latestDay
        return next.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    // MARK: one level down

    /// This week's check-in (what changed, the proposal, accept / keep / tweak), goal progress, the check-in day and the history.
    private func checkInScreen(_ st: StrategyState) -> some View {
        List {
            if st.aggressive.isOn { Section { AggressiveBanner(status: st.aggressive, floor: st.coachFloor) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            checkInSections(st)
            goalProgress(st)
            Section {
                Picker("Check-In Day", selection: $weekday) { ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) } }
                    .onChange(of: weekday) { _, v in StrategyStore.checkInWeekday = v }
                NavigationLink(value: StrategyRoute.history) { Text("Check-in History") }
            }
        }
        .navigationTitle("Check-in").navigationBarTitleDisplayMode(.inline)
    }

    /// The rate screen: the goal weight (when there is a goal to reach) and the pace. Switching to Lose or Gain from a goal with no usable goal
    /// weight lands here with the new type waiting (`pendingKind`) until a goal weight is entered.
    private func rateScreen(_ st: StrategyState) -> some View {
        let kind = pendingKind ?? goals.first?.kind ?? .maintain
        let w = st.weightKg
        return List {
            if kind != .maintain, let w {
                let typed = parseNumber(goalWeightText).map { unit.toKg($0) }
                let valid = goalWeightValid(kind, w)
                let changed = pendingKind != nil || abs((typed ?? 0) - (goals.first?.goalKg ?? 0)) > 0.05
                Section {
                    LabeledContent("Goal Weight") {
                        HStack(spacing: 4) {
                            TextField("0.0", text: $goalWeightText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($goalWeightFocused)
                                .accessibilityLabel("Goal weight").accessibilityIdentifier("plan-goal-weight-field")
                            Text(unit.rawValue).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        goalWeightFocused = false
                        if let k = pendingKind { commitPendingGoal(k, w) } else if let typed, let g = goals.first { g.goalKg = typed; try? context.save() }
                    } label: { Text(pendingKind.map { "Switch to \($0.rawValue.capitalized)" } ?? "Save Goal Weight").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(!valid || !changed)
                        .accessibilityIdentifier("plan-goal-weight-save")
                } footer: {
                    if !goalWeightText.isEmpty, !valid {
                        Text("A goal to \(kind == .lose ? "lose" : "gain") must be \(kind == .lose ? "below" : "above") your trend weight, \(Fmt.weight(w, unit)) \(unit.rawValue).").foregroundStyle(.orange)
                    } else {
                        Text("Your trend weight is \(Fmt.weight(w, unit)) \(unit.rawValue).")
                    }
                }
            }
            if pendingKind == nil {
                Section {
                    rateRow(st)
                } header: { Text("Weekly Rate") } footer: {
                    Text(kind == .maintain ? "You are holding your weight. Choose Lose or Gain on the Plan screen to set a rate."
                                           : "Today's calories change as soon as you let go of the slider. Check-ins fine-tune them each week.")
                }
            }
            if pendingKind == nil { rateResult(st) }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Rate").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if pendingKind == nil, let g = goals.first, g.kind != .maintain { goalWeightText = unit.fromKg(g.goalKg).formatted(.number.precision(.fractionLength(1)).grouping(.never)) }
            else if pendingKind != nil { goalWeightFocused = true }                      // switching: the one thing to type
        }
        .onDisappear { pendingKind = nil; goalWeightText = "" }
    }

    /// More: everything that is not the target, the goal or the check-in. The floors and caps live once, in Advanced > Safety Limits.
    private func moreScreen(_ st: StrategyState) -> some View {
        List {
            Section {
                NavigationLink(value: StrategyRoute.checkIn) { Label("Check-in and History", systemImage: "checklist") }.accessibilityIdentifier("plan-more-checkin")
                NavigationLink(value: StrategyRoute.phases) {
                    LabeledContent { Text(phaseSummary) } label: { Label("Diet Phases", systemImage: "calendar") }
                }
                .accessibilityIdentifier("plan-more-phases")
                Button { showDietSetup = true } label: {
                    LabeledContent { Text(st.macros.guided == nil ? "Balanced" : "Guided") } label: { Label("Redo Diet Setup", systemImage: "arrow.counterclockwise") }
                }
                .foregroundStyle(.primary).accessibilityIdentifier("plan-more-diet-setup")
            }
            Section {
                NavigationLink(value: StrategyRoute.advanced) { Label("Advanced", systemImage: "slider.horizontal.3") }.accessibilityIdentifier("plan-more-advanced")
            } footer: {
                Text("Macro split, calorie schedule, goal weight and the safety limits the coach keeps.")
            }
        }
        .navigationTitle("More").navigationBarTitleDisplayMode(.inline)
    }

    /// Everything adjusted less often: the target's macros, goal weight and profile, the calorie schedule, the macro split, diet phases, and the limits the coach keeps.
    private func advancedScreen(_ st: StrategyState) -> some View {
        List {
            targetsSection(st)
            Section {
                Button { goalPick = nil; showGoal = true } label: {
                    LabeledContent("Goal Weight and Profile") { HStack(spacing: 6) { Text(goalText(st)); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) } }
                }
                .foregroundStyle(.primary)
                NavigationLink(value: StrategyRoute.macros) { LabeledContent("Macro Split", value: st.macros.proteinGrams.map { "\(Int($0)) g protein" } ?? "\(st.macros.proteinPerKg.formatted(.number.precision(.fractionLength(1)))) g/kg protein") }
            }
            Section("Calorie Schedule") {
                Picker("Schedule", selection: Binding(get: { schedule.kind }, set: { schedule.kind = $0; StrategyStore.schedule = schedule })) {
                    Text("Same Every Day").tag(CalorieSchedule.Kind.even)
                    Text("Higher on Training Days").tag(CalorieSchedule.Kind.training)
                }
                if schedule.kind == .training {
                    NavigationLink(value: StrategyRoute.trainingDays) {
                        LabeledContent("Training Days", value: schedule.trainingWeekdays.sorted().map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: " "))
                    }
                    Stepper("Extra: +\(Int(schedule.bumpKcal)) kcal", value: Binding(get: { schedule.bumpKcal }, set: { schedule.bumpKcal = $0; StrategyStore.schedule = schedule }), in: 50...600, step: 50)
                }
            }
            Section {
                LabeledContent("Coach Floor", value: "\(NumFmt.grouped(st.coachFloor)) kcal")
                LabeledContent("Lowest Manual Target", value: "900 kcal")
                LabeledContent("Fastest Loss", value: "1.5% of body weight a week")
                LabeledContent("Fastest Gain", value: "0.5% of body weight a week")
                LabeledContent("Check-in Step", value: "150 kcal at most")
                if st.aggressive.isOn { AggressiveBanner(status: st.aggressive, floor: st.coachFloor).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            } header: { Text("Safety Limits") } footer: {
                Text("Targets stay at or above the coach floor unless you type a lower number yourself; that starts an aggressive cut of \(StrategyLimits.aggressiveMaxDays) days at most. A check-in moves calories by 75 at most when confidence is low or fewer than 21 days are complete.")
            }
            Section { NavigationLink(value: StrategyRoute.expenditure) { Label("How Expenditure Works", systemImage: "flame") } }
        }
        .navigationTitle("Advanced").navigationBarTitleDisplayMode(.inline)
    }

    private var phaseSummary: String {
        guard let p = PhasePlan.active(phases, on: .now) else { return phases.isEmpty ? "None" : "Between phases" }
        let week = (Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: p.start), to: .now).day ?? 0) / 7 + 1
        return "\(p.kind.title) · week \(week)"
    }

    private func goalText(_ st: StrategyState) -> String {
        guard let p = st.plan else { return "Not set" }
        let w = p.goalKg.map { "\(Fmt.weight($0, unit)) \(unit.rawValue)" }
        switch p.kind {
        case .lose: return "Cut to \(w ?? "—")"
        case .gain: return "Gain to \(w ?? "—")"
        case .maintain: return "Maintain"
        }
    }

    @ViewBuilder private func rateRow(_ st: StrategyState) -> some View {
        if let p = st.plan, p.kind != .maintain {
            if let phase = p.phase {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent("Rate", value: "\(paceWord(p.kind, kgPerWeek: abs(phase.rateKgPerWeek), st)) · \(Fmt.rate(phase.rateKgPerWeek, unit))")
                    Text("Set by your \(phase.kind.title) phase.\(arrivalText(st, kgPerWeek: abs(phase.rateKgPerWeek)))").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                // MacroFactor-style: the rate big, a plain word for it, a slider, and what it means for today right under it
                let upper = max(unit.fromKg(StrategyLimits.maxRateKgPerWeek(for: p.kind, weightKg: st.weightKg ?? 80)), 0.2)
                VStack(alignment: .leading, spacing: 8) {
                    RateHeadline(kind: p.kind, rate: rate, unit: unit, weightKg: st.weightKg)
                    Slider(value: $rate, in: 0.1...upper, step: 0.1) { Text("Rate") } minimumValueLabel: { Text("Slower").font(.caption2) } maximumValueLabel: { Text("Faster").font(.caption2) }
                        onEditingChanged: { editing in if !editing { commitRate(st) } }
                        .tint(.actionGreen)
                    if let w = st.weightKg, StrategyLimits.isFastCut(kind: p.kind, kgPerWeek: unit.toKg(rate), weightKg: w) { FastCutNote() }
                }
                .padding(.vertical, 4)
            }
        } else {
            LabeledContent("Rate", value: st.plan == nil ? "Set a Goal First" : "Holding Weight")
        }
    }

    /// The rate in a word ("Moderate", "Aggressive"), the same words the goal setup uses.
    private func paceWord(_ kind: GoalKind, kgPerWeek: Double, _ st: StrategyState) -> String {
        Pace.word(kind, kgPerWeek: kgPerWeek, weightKg: st.weightKg)
    }

    /// " Goal around Mar 14." at the rate the floors and caps actually allow; empty when it can't be worked out.
    private func arrivalText(_ st: StrategyState, kgPerWeek: Double) -> String {
        guard let p = st.plan, p.kind != .maintain, let goal = p.goalKg, let w = st.weightKg, kgPerWeek > 0.01 else { return "" }
        var effective = kgPerWeek
        if let e = st.expenditure { effective = abs(TargetPlanner.plan(expenditure: e, kind: p.kind, requestedRateKgPerWeek: kgPerWeek, weightKg: w, coachFloor: st.coachFloor).effectiveRateKgPerWeek) }
        guard effective > 0.01, p.kind == .lose ? goal < w : goal > w,
              let date = Calendar.current.date(byAdding: .day, value: Int((abs(goal - w) / effective * 7).rounded(.up)), to: .now) else { return "" }
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        let when = sameYear ? date.formatted(.dateTime.month(.abbreviated).day()) : date.formatted(.dateTime.month(.abbreviated).day().year())
        return " Goal around \(when)."
    }

    /// What the rate on the slider gives you: the day's calories and macros and when you'd reach the goal, updated live as you drag.
    @ViewBuilder private func rateResult(_ st: StrategyState) -> some View {
        if let p = st.plan, p.kind != .maintain, p.phase == nil, let e = st.expenditure, let w = st.weightKg {
            let o = TargetPlanner.plan(expenditure: e, kind: p.kind, requestedRateKgPerWeek: unit.toKg(rate), weightKg: w, coachFloor: st.coachFloor)
            let fast = StrategyLimits.isFastCut(kind: p.kind, kgPerWeek: unit.toKg(rate), weightKg: w)
            let m = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: st.macros, protectProtein: fast)
            Section {
                PlanResult(kcal: o.kcal, macros: m, goalDate: goalDate(st, kgPerWeek: abs(o.effectiveRateKgPerWeek)))
                if o.floorLimited { Label(CoachFmt.floorLimitedNote(kind: p.kind, floor: o.floor, effectiveKgPerWeek: o.effectiveRateKgPerWeek, unit: unit), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
            } header: { Text("Your Plan") } footer: {
                if st.aggressive.isOn { Text("You typed a target below the coach floor yourself, so it stays until that cut ends.") }
            }
        }
    }

    /// The day you'd reach the goal weight at this rate (after the floor and cap), or nil.
    private func goalDate(_ st: StrategyState, kgPerWeek: Double) -> Date? {
        guard let p = st.plan, p.kind != .maintain, let goal = p.goalKg, let w = st.weightKg, kgPerWeek > 0.01, p.kind == .lose ? goal < w : goal > w else { return nil }
        return Calendar.current.date(byAdding: .day, value: Int((abs(goal - w) / kgPerWeek * 7).rounded(.up)), to: .now)
    }

    /// Saves the rate and, like MacroFactor, moves today's target there at once (check-ins then fine-tune it). A cut you typed below the floor
    /// yourself is left alone until it ends.
    private func commitRate(_ st: StrategyState) {
        guard let g = goals.first, let p = st.plan, p.kind != .maintain else { return }
        let w = st.weightKg ?? 80
        let capped = min(unit.toKg(rate), StrategyLimits.maxRateKgPerWeek(for: p.kind, weightKg: w))
        g.rateKgPerWeek = (p.kind == .lose ? -1 : 1) * capped
        try? context.save()
        guard !st.aggressive.isOn, let e = st.expenditure, st.weightKg != nil else { return }
        let o = TargetPlanner.plan(expenditure: e, kind: p.kind, requestedRateKgPerWeek: capped, weightKg: w, coachFloor: st.coachFloor)
        guard abs(o.kcal - (st.target?.kcal ?? 0)) >= 5 else { return }
        let m = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: st.macros, protectProtein: StrategyLimits.isFastCut(kind: p.kind, kgPerWeek: capped, weightKg: w))
        TargetWriter.write(kcal: o.kcal, macros: m, source: "plan", effectiveFrom: .now, context: context)
    }

}

/// Pick the training days: a plain list of toggles.
struct TrainingDaysView: View {
    @Binding var schedule: CalorieSchedule
    var body: some View {
        List {
            ForEach(1...7, id: \.self) { d in
                Toggle(Calendar.current.weekdaySymbols[d - 1], isOn: Binding(
                    get: { schedule.trainingWeekdays.contains(d) },
                    set: { on in if on { schedule.trainingWeekdays.insert(d) } else { schedule.trainingWeekdays.remove(d) }; StrategyStore.schedule = schedule }))
            }
        }
        .navigationTitle("Training Days").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Aggressive-mode banner

/// "Aggressive cut · day 3 of max 7". Turns orange after day 7 and says what to do. Shown wherever targets are shown.
struct AggressiveBanner: View {
    let status: AggressiveStatus
    let floor: Double

    var body: some View {
        switch status {
        case .off: EmptyView()
        case .active(let day):
            banner(color: .yellow, symbol: "flame", title: "Aggressive cut · day \(day) of max \(StrategyLimits.aggressiveMaxDays)",
                   detail: "Your target is below the \(NumFmt.grouped(floor)) kcal coach floor. Short-term only; protein stays high.")
        case .expired(let day):
            banner(color: .orange, symbol: "exclamationmark.triangle.fill", title: "Aggressive cut · day \(day), past the \(StrategyLimits.aggressiveMaxDays)-day limit",
                   detail: "Return to \(NumFmt.grouped(floor)) kcal or take a diet break. This won't end or extend by itself.")
        }
    }

    private func banner(color: Color, symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.headline).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(color)
                Text(detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(color.opacity(0.5), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// The banner on screens that don't build the whole strategy state (Summary, Food Log): reads the stored target and cached floor.
struct AggressiveBannerHost: View {
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    private var model = ExpenditureModel.shared
    var body: some View {
        let _ = model.snapshot.trend.count                         // re-evaluate when a new weight changes the coach floor
        let floor = StrategyStore.coachFloor
        let _ = stampStart(floor)
        AggressiveBanner(status: AggressiveMode.status(targetKcal: targets.baseTarget(on: .now)?.kcal, coachFloor: floor, startedOn: StrategyStore.aggressiveStart, today: .now), floor: floor)
    }

    private func stampStart(_ floor: Double) {
        if let t = targets.baseTarget(on: .now), t.kcal < floor, StrategyStore.aggressiveStart == nil { StrategyStore.aggressiveStart = Calendar.current.startOfDay(for: .now) }
    }
}

// MARK: - Tweak sheet

struct TweakTargetsSheet: View {
    let weightKg: Double, settings: MacroSettings, coachFloor: Double, aggressive: Bool
    let onSave: (Double, MacroTargets) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kcal: String
    @State private var protein: String
    @State private var carbs: String
    @State private var fat: String
    @State private var lastAuto: MacroTargets

    init(kcal: Double, macros: MacroTargets, weightKg: Double, settings: MacroSettings, coachFloor: Double, aggressive: Bool, onSave: @escaping (Double, MacroTargets) -> Void) {
        self.weightKg = weightKg; self.settings = settings; self.coachFloor = coachFloor; self.aggressive = aggressive; self.onSave = onSave
        _kcal = State(initialValue: NumFmt.int(kcal)); _protein = State(initialValue: NumFmt.int(macros.protein))
        _carbs = State(initialValue: NumFmt.int(macros.carbs)); _fat = State(initialValue: NumFmt.int(macros.fat)); _lastAuto = State(initialValue: macros)
    }

    private var check: ManualTargetCheck? { parseNumber(kcal).map { ManualTarget.check($0, coachFloor: coachFloor) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberRow(label: "Calories", text: $kcal, unit: "kcal", tint: .calories)
                    if let c = check, c.level == .belowCoachFloor {
                        Label("Below the \(NumFmt.grouped(coachFloor)) kcal coach floor. Allowed, but it starts a short-term aggressive cut (7 days max, never extended automatically).", systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    }
                    if let c = check, c.level == .raisedToMinimum {
                        Label("900 kcal is the lowest this app allows. It will be saved as 900.", systemImage: "exclamationmark.octagon.fill").font(.footnote).foregroundStyle(.red)
                    }
                    NumberRow(label: "Protein", text: $protein, unit: "g", tint: .protein)
                    NumberRow(label: "Carbs", text: $carbs, unit: "g", tint: .carbs)
                    NumberRow(label: "Fat", text: $fat, unit: "g", tint: .fat)
                } footer: { Text("Edit the proposed targets before they take effect. Macros recalculate when you change calories, until you edit one yourself.") }
            }
            .keyboardDone()
            .navigationTitle("Tweak Targets").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.tint(.primary) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        guard let k = parseNumber(kcal), k > 0 else { return }
                        onSave(k, MacroTargets(protein: parseNumber(protein) ?? 0, carbs: parseNumber(carbs) ?? 0, fat: parseNumber(fat) ?? 0)); dismiss()
                    }.tint(.actionGreen)
                }
            }
            .onChange(of: kcal) { _, v in
                // recalculate the macros only while they still match the last automatic split (i.e. you haven't edited one)
                guard let k = parseNumber(v), k >= 900,
                      parseNumber(protein) == lastAuto.protein, parseNumber(carbs) == lastAuto.carbs, parseNumber(fat) == lastAuto.fat else { return }
                let m = MacroSplit.compute(kcal: k, weightKg: weightKg, settings: settings, protectProtein: k < coachFloor)
                lastAuto = m; protein = NumFmt.int(m.protein); carbs = NumFmt.int(m.carbs); fat = NumFmt.int(m.fat)
            }
        }
    }
}

// MARK: - History

struct CheckInHistoryView: View {
    @Query(sort: \CheckIn.date, order: .reverse) private var checkIns: [CheckIn]

    var body: some View {
        List {
            if checkIns.isEmpty { ContentUnavailableView("No check-ins yet", systemImage: "checklist", description: Text("Your weekly check-ins appear here.")).listRowBackground(Color.clear) }
            ForEach(checkIns) { c in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        if let p = proposal(c) {
                            ForEach(p.reasons, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) }
                        } else { Text("No details saved.").font(.footnote).foregroundStyle(.secondary) }
                    }
                } label: {
                    HStack {
                        Image(systemName: c.accepted == true ? "checkmark.circle.fill" : c.accepted == false ? "minus.circle.fill" : "circle.dashed")
                            .foregroundStyle(c.accepted == true ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.date.formatted(.dateTime.month(.abbreviated).day().year()))
                            Text(c.accepted == true ? "\(NumFmt.grouped(c.oldKcal)) → \(NumFmt.grouped(c.newKcal)) kcal" : c.accepted == false ? "Kept \(NumFmt.grouped(c.oldKcal)) kcal" : "Pending")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Check-ins").navigationBarTitleDisplayMode(.inline)
    }

    private func proposal(_ c: CheckIn) -> CheckInProposal? {
        c.proposalJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode(CheckInProposal.self, from: $0) }
    }
}

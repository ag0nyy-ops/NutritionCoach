import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

enum StrategyRoute: Hashable { case history, phases, macros, expenditure, trainingDays, checkIn, advanced }

/// The Plan tab. First screen: goal, rate, daily target, diet style, next check-in, Advanced. The weekly check-in and everything adjustable less often
/// (phases, macro split, calorie schedule, safety limits) are one level down. UI only: the numbers come from `StrategyState` / `PlanResolver` as before.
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
            ScrollViewReader { proxy in
            List {
                if st.aggressive.isOn { Section { AggressiveBanner(status: st.aggressive, floor: st.coachFloor) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
                if st.target == nil && st.expenditure == nil {
                    setupSection
                    Section { dietStyleRow(st); NavigationLink(value: StrategyRoute.advanced) { Text("Advanced") } }
                } else {
                    // The whole plan in six rows; everything else is one level down.
                    Section {
                        goalRow(st)
                        rateRow(st)
                        dailyTargetRow(st)
                        dietStyleRow(st)
                        NavigationLink(value: StrategyRoute.checkIn) { LabeledContent("Next Check-in", value: checkInSummary) }
                        if let c = thisWeek, let p = proposal {
                            if c.accepted == nil { checkInInline(c, p, st) } else if answeredHere { doneRow(c, p) }
                        }
                        NavigationLink(value: StrategyRoute.advanced) { Text("Advanced") }
                    } footer: {
                        Text("Changing your goal updates today's calories; a changed rate follows at your next check-in. Advanced has diet phases, the macro split, the calorie schedule and the safety limits.")
                    }
                    .id("program")
                }
            }
            #if DEBUG
            .task { if UserDefaults.standard.string(forKey: "strategyRoute") == "program" { try? await Task.sleep(for: .seconds(1.5)); proxy.scrollTo("program", anchor: .top) } }
            #endif
            .contentMargins(.bottom, 80, for: .scrollContent)
            .navigationTitle("Plan")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Profile and Settings", systemImage: "person.crop.circle") { showSettings = true }.tint(.primary)
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: { Task { await model.refresh(context) } }) { SettingsView() }
            .sheet(isPresented: $showDietSetup) {
                DietSetupView(kcal: st.target?.kcal, weightKg: st.weightKg ?? 80, unit: unit, initialGoal: DietGoal(rawValue: goals.first?.kind.rawValue ?? "") ?? .maintain, existing: StrategyStore.macros.guided) { result in finishDietSetup(result, st) }
                    .presentationDetents([.large]).presentationDragIndicator(.visible)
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
                }
            }
            .sheet(isPresented: $showGoal, onDismiss: { goalPick = nil; Task { await model.refresh(context) } }) { GoalSetupView(startKind: goalPick) }
            .sheet(isPresented: $showTweak) { tweakSheet(st) }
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
                    switch r { case "phases": path = [.phases]; case "macros": path = [.macros]; case "history": path = [.history]; case "goal": showGoal = true; case "tweak": showTweak = true; case "checkin": path = [.checkIn]; case "advanced": path = [.advanced]; default: break }
                }
            }
            #endif
            }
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
                Label("Set Up Your Plan", systemImage: "target")
            } description: {
                Text("Choose a goal and a weekly rate. Calories follow from your expenditure.")
            } actions: {
                Button("Get Started") { showGoal = true }.buttonStyle(.borderedProminent).tint(.actionGreen)
            }
            .listRowBackground(Color.clear)
        }
    }

    // MARK: goal progress

    @ViewBuilder private func goalProgress(_ st: StrategyState) -> some View {
        if let g = goals.first, g.kind != .maintain, let w = st.weightKg {
            let span = abs(g.startKg - g.goalKg)
            let moved = g.kind == .lose ? g.startKg - w : w - g.startKg
            let frac = span > 0 ? min(1, max(0, moved / span)) : 0
            Section("Goal Progress") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int((frac * 100).rounded()))%").font(.system(.largeTitle, weight: .semibold))
                        Text("to \(Fmt.weight(g.goalKg, unit)) \(unit.rawValue)").foregroundStyle(.secondary)
                    }
                    ProgressView(value: frac).tint(.actionGreen)
                    HStack { Text("Start \(Fmt.weight(g.startKg, unit))"); Spacer(); Text("Now \(Fmt.weight(w, unit))"); Spacer(); Text("Goal \(Fmt.weight(g.goalKg, unit))") }
                        .font(.footnote).foregroundStyle(.secondary)
                }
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

    /// A waiting check-in answered on the Plan screen itself: Accept (or Keep, or Return) is one tap, Tweak is two (open, Save).
    /// The numbers behind it, the diet-break option and the history stay one level down in Next Check-in.
    private func checkInInline(_ c: CheckIn, _ p: CheckInProposal, _ st: StrategyState) -> some View {
        let title = p.action == .adjust ? "Accept" : p.action == .keep ? "Keep Current" : "Return to \(NumFmt.grouped(p.newKcal)) kcal"
        let answer = Button { answeredHere = true; if p.action == .keep { keep(c) } else { accept(c, p, st) } } label: { Text(title).font(.headline).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).tint(p.action == .adjust ? Color.actionGreen : p.action == .keep ? Color.gray : Color.actionOrange)
            .accessibilityIdentifier("checkin-inline-answer")
        let tweak = Button { answeredHere = true; showTweak = true } label: { Text("Tweak…").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).tint(.primary).accessibilityIdentifier("checkin-inline-tweak")
        return VStack(alignment: .leading, spacing: 10) {
            Text(p.headline).font(.subheadline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { answer; tweak }
                VStack(spacing: 10) { answer; tweak }
            }
            .controlSize(.large)
        }
        .padding(.vertical, 4)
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
        HStack {
            Label(c.accepted == true ? "Targets updated" : "Keeping current targets", systemImage: c.accepted == true ? "checkmark.circle.fill" : "minus.circle.fill")
                .symbolEffect(.bounce, value: c.accepted)
                .foregroundStyle(c.accepted == true ? .green : .secondary)
            Spacer()
            Button("Undo") { undo(c) }.buttonStyle(.borderless)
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
            .presentationDetents([.height(440), .large]).presentationDragIndicator(.visible)
            .presentationBackground(Color.page)          // opaque: the glass sheet let the green Accept button blur through behind the macro rows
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
        let proteinSub = unit == .lb ? "\(perLb.formatted(.number.precision(.fractionLength(1)))) g/lb" : "\(st.macros.proteinPerKg.formatted(.number.precision(.fractionLength(1)))) g/kg"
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

    // MARK: first screen rows

    /// Opens the guided diet setup (the five questions that decide the macro split).
    private func dietStyleRow(_ st: StrategyState) -> some View {
        Button { showDietSetup = true } label: {
            LabeledContent("Diet Style") { HStack(spacing: 6) { Text(st.macros.guided == nil ? "Balanced" : "Guided"); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) } }
        }
        .foregroundStyle(.primary)
    }

    /// Lose / Maintain / Gain. A segmented control changes the goal in place. Maintain needs nothing more; Lose or Gain keep the goal weight you
    /// already have when it is on the right side of your weight, otherwise a goal weight is asked for right here. The new goal sets today's target
    /// at once, through the same planner and writer the goal setup used (rate cap and coach floor apply); weekly check-ins stay for adjustments.
    private func goalRow(_ st: StrategyState) -> some View {
        let current = goals.first?.kind ?? .maintain
        let shown = pendingKind ?? current
        return VStack(alignment: .leading, spacing: 8) {
            Picker("Goal", selection: Binding(get: { shown }, set: { selectGoal($0, st) })) {
                Text("Lose").tag(GoalKind.lose); Text("Maintain").tag(GoalKind.maintain); Text("Gain").tag(GoalKind.gain)
            }
            .pickerStyle(.segmented)
            if let k = pendingKind, let w = st.weightKg {
                let valid = goalWeightValid(k, w)
                LabeledContent("Goal Weight") {
                    HStack(spacing: 4) {
                        TextField("0.0", text: $goalWeightText).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($goalWeightFocused)
                            .accessibilityLabel("Goal weight").accessibilityIdentifier("goal-weight-field")
                        Text(unit.rawValue).foregroundStyle(.secondary)
                    }
                }
                Text(valid || goalWeightText.isEmpty ? "Your trend weight is \(Fmt.weight(w, unit)) \(unit.rawValue)." : "A goal to \(k == .lose ? "lose" : "gain") must be \(k == .lose ? "below" : "above") \(Fmt.weight(w, unit)) \(unit.rawValue).")
                    .font(.footnote).foregroundStyle(valid || goalWeightText.isEmpty ? Color.secondary : Color.orange)
                Button("Switch to \(k.rawValue.capitalized)") { commitPendingGoal(k, w) }
                    .buttonStyle(.borderedProminent).tint(.actionGreen).disabled(!valid)
            } else {
                Text(goalCaption(st)).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func goalWeightValid(_ k: GoalKind, _ weightKg: Double) -> Bool {
        guard let g = parseNumber(goalWeightText).map({ unit.toKg($0) }), (20...400).contains(g) else { return false }
        return k == .lose ? g < weightKg : g > weightKg
    }

    private func selectGoal(_ k: GoalKind, _ st: StrategyState) {
        let current = goals.first?.kind ?? .maintain
        guard k != current || pendingKind != nil else { return }
        if k == current { pendingKind = nil; goalWeightFocused = false; return }              // back to what it was: nothing to change
        guard let w = st.weightKg else { goalPick = k; showGoal = true; return }              // no weight yet: the setup sheet asks for it
        if k == .maintain { applyGoal(.maintain, goalKg: w, weightKg: w); return }
        if let g = goals.first, g.kind != .maintain, (k == .lose ? g.goalKg < w : g.goalKg > w), (20...400).contains(g.goalKg) {
            applyGoal(k, goalKg: g.goalKg, weightKg: w); return                               // the goal weight you already had still makes sense
        }
        goalWeightText = ""; pendingKind = k; goalWeightFocused = true
    }

    private func commitPendingGoal(_ k: GoalKind, _ w: Double) {
        guard let g = parseNumber(goalWeightText).map({ unit.toKg($0) }), goalWeightValid(k, w) else { return }
        goalWeightFocused = false
        applyGoal(k, goalKg: g, weightKg: w)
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

    private func goalCaption(_ st: StrategyState) -> String {
        guard let g = goals.first else { return "No goal set yet." }
        guard g.kind != .maintain, let w = st.weightKg else { return "Holding your weight." }
        let span = abs(g.startKg - g.goalKg), moved = g.kind == .lose ? g.startKg - w : w - g.startKg
        let pct = span > 0 ? Int((min(1, max(0, moved / span)) * 100).rounded()) : 0
        return "\(pct)% of the way from \(Fmt.weight(g.startKg, unit)) to \(Fmt.weight(g.goalKg, unit)) \(unit.rawValue). Now \(Fmt.weight(w, unit))."
    }

    /// The target in force today: the big number, with the macros under it.
    private func dailyTargetRow(_ st: StrategyState) -> some View {
        let t = st.target
        return VStack(alignment: .leading, spacing: 2) {
            Text("Daily Target").font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(t.map { NumFmt.grouped($0.kcal) } ?? "—").font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit().foregroundStyle(Color.calories)
                    .rolling(t?.kcal ?? 0)
                Text("kcal").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }
            if let t { Text("Protein \(NumFmt.int(t.protein)) g · Carbs \(NumFmt.int(t.carbs)) g · Fat \(NumFmt.int(t.fat)) g").font(.footnote).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Daily target, \(t.map { NumFmt.grouped($0.kcal) } ?? "not set") kcal")
    }

    /// "Ready now" while this week's check-in waits for an answer; otherwise when the next one comes.
    private var checkInSummary: String {
        if let c = thisWeek, proposal != nil {
            if c.accepted == nil { return "Ready now" }
            let next = Calendar.current.date(byAdding: .day, value: 7, to: latestDay) ?? latestDay
            return "Done · next \(next.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
        }
        let next = Calendar.current.date(byAdding: .day, value: 7, to: latestDay) ?? latestDay
        return next.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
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

    /// Everything adjusted less often: the target's macros, goal weight and profile, the calorie schedule, the macro split, diet phases, and the limits the coach keeps.
    private func advancedScreen(_ st: StrategyState) -> some View {
        List {
            targetsSection(st)
            Section {
                Button { goalPick = nil; showGoal = true } label: {
                    LabeledContent("Goal Weight and Profile") { HStack(spacing: 6) { Text(goalText(st)); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) } }
                }
                .foregroundStyle(.primary)
                NavigationLink(value: StrategyRoute.phases) { LabeledContent("Diet Phases", value: phaseSummary) }
                NavigationLink(value: StrategyRoute.macros) { LabeledContent("Macro Split", value: "\(st.macros.proteinPerKg.formatted(.number.precision(.fractionLength(1)))) g/kg protein") }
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
                LabeledContent("Fastest Loss", value: "1.0% of body weight a week")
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
                let upper = max(unit.fromKg(StrategyLimits.maxRateKgPerWeek(for: p.kind, weightKg: st.weightKg ?? 80)), 0.2)
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Rate", value: "\(paceWord(p.kind, kgPerWeek: unit.toKg(rate), st)) · \(p.kind == .lose ? "−" : "+")\(rate.formatted(.number.precision(.fractionLength(1)))) \(unit.rawValue)/wk")
                    Slider(value: $rate, in: 0.1...upper, step: 0.1) { Text("Rate") } minimumValueLabel: { Text("Gentle").font(.caption2) } maximumValueLabel: { Text("Fast").font(.caption2) }
                        onEditingChanged: { editing in if !editing { commitRate(st) } }
                        .tint(.actionGreen)
                    Text("Safe range for you: 0.1 to \(upper.formatted(.number.precision(.fractionLength(1)))) \(unit.rawValue) a week.\(arrivalText(st, kgPerWeek: unit.toKg(rate)))").font(.footnote).foregroundStyle(.secondary)
                    rateNote(st)
                }
            }
        } else {
            LabeledContent("Rate", value: st.plan == nil ? "Set a goal first" : "Holding weight")
        }
    }

    /// The rate in a word, by share of body weight per week.
    private func paceWord(_ kind: GoalKind, kgPerWeek: Double, _ st: StrategyState) -> String {
        guard let w = st.weightKg, w > 0 else { return kind == .lose ? "Losing" : "Gaining" }
        let pct = kgPerWeek / w * 100
        if kind == .lose { return pct < 0.3 ? "Gentle" : pct < 0.6 ? "Steady" : pct < 0.85 ? "Brisk" : "Fast" }
        return pct < 0.2 ? "Lean" : pct < 0.4 ? "Steady" : "Fast"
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

    private func pctText(_ st: StrategyState) -> String {
        guard let w = st.weightKg else { return "" }
        return " · \((unit.toKg(rate) / w * 100).formatted(.number.precision(.fractionLength(2))))%"
    }

    @ViewBuilder private func rateNote(_ st: StrategyState) -> some View {
        if let p = st.plan, let e = st.expenditure, let w = st.weightKg {
            let o = TargetPlanner.plan(expenditure: e, kind: p.kind, requestedRateKgPerWeek: unit.toKg(rate), weightKg: w, coachFloor: st.coachFloor)
            VStack(alignment: .leading, spacing: 4) {
                Text("Targets would be \(NumFmt.grouped(o.kcal)) kcal at this rate.").font(.footnote).foregroundStyle(.secondary)
                if o.floorLimited { Label(CoachFmt.floorLimitedNote(kind: p.kind, floor: o.floor, effectiveKgPerWeek: o.effectiveRateKgPerWeek, unit: unit), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
                if o.rateCapped { Label("Capped at \(p.kind == .lose ? "1.0" : "0.5")% of body weight per week.", systemImage: "hand.raised.fill").font(.footnote).foregroundStyle(.orange) }
                if let t = st.target, abs(o.kcal - t.kcal) >= 25, !st.aggressive.isOn {
                    Button("Apply \(NumFmt.grouped(o.kcal)) kcal now") {
                        let m = MacroSplit.compute(kcal: o.kcal, weightKg: w, settings: st.macros)
                        TargetWriter.write(kcal: o.kcal, macros: m, source: "plan", effectiveFrom: .now, context: context)
                    }.font(.footnote.weight(.semibold)).tint(.actionGreen)
                    Text("Check-ins move calories toward this by at most 150 a week; Apply jumps there now.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func commitRate(_ st: StrategyState) {
        guard let g = goals.first, let p = st.plan, p.kind != .maintain else { return }
        let w = st.weightKg ?? 80
        let capped = min(unit.toKg(rate), StrategyLimits.maxRateKgPerWeek(for: p.kind, weightKg: w))
        g.rateKgPerWeek = (p.kind == .lose ? -1 : 1) * capped
        try? context.save()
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
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(color.opacity(0.5), lineWidth: 1))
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

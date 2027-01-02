import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

struct SettingsView: View {
    @ScaledMetric(relativeTo: .body) private var goalFieldWidth: CGFloat = 90          // grows with the text so the weight isn't cut off
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(filter: #Predicate<Goal> { $0.isActive }, sort: \Goal.startDate, order: .reverse) private var goals: [Goal]
    private var prefs = TrendPrefs()
    @AppStorage(SettingsKey.healthEnabled, store: SharedStore.defaults) private var healthOn = false
    @AppStorage(SettingsKey.reminderOn, store: SharedStore.defaults) private var reminderOn = false
    @AppStorage(SettingsKey.reminderMinutes, store: SharedStore.defaults) private var reminderMinutes = 450
    @State private var status = ""
    @State private var reminderNote = ""
    @State private var busy = false
    @State private var goalKind: GoalKind?
    @State private var goalText = ""
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @State private var mealNames: [Meal: String] = Dictionary(uniqueKeysWithValues: Meal.allCases.map { ($0, MealNames.name($0)) })
    @State private var tKcal = ""
    @State private var tProtein = ""
    @State private var tCarbs = ""
    @State private var tFat = ""
    @AppStorage(SettingsKey.usdaKey, store: SharedStore.defaults) private var usdaKey = ""
    @AppStorage(SettingsKey.profileSex, store: SharedStore.defaults) private var profileSex = ""
    @AppStorage(SettingsKey.profileBirth, store: SharedStore.defaults) private var profileBirth = 0.0
    @AppStorage(SettingsKey.profileHeightCm, store: SharedStore.defaults) private var profileHeightCm = 0.0
    @AppStorage(SettingsKey.profileActivity, store: SharedStore.defaults) private var profileActivity = ActivityLevel.light.rawValue
    @State private var ageText = ""
    @State private var showGoalSetup = false
    @AppStorage(SettingsKey.photoCloud, store: SharedStore.defaults) private var photoCloud = false
    @AppStorage(HealthNutrition.writeKey, store: SharedStore.defaults) private var writeNutrition = true
    private var importModel = HealthImportModel.shared
    @FocusState private var goalFocused: Bool
    private let health = HealthWeightStore()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { showGoalSetup = true } label: {
                        HStack { settingsLabel("Goal & Plan", "target", .green); Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
                    }
                    .foregroundStyle(.primary)
                    NavigationLink { Form { goalSection }.keyboardDone().navigationTitle("Goal").navigationBarTitleDisplayMode(.inline) } label: { settingsLabel("Goal Type", "flag", .orange) }
                    NavigationLink { Form { energyProfileSection }.keyboardDone().navigationTitle("Energy Profile").navigationBarTitleDisplayMode(.inline) } label: { settingsLabel("Energy Profile", "person.text.rectangle", .blue) }
                    NavigationLink { Form { targetsSection }.keyboardDone().navigationTitle("Daily Targets").navigationBarTitleDisplayMode(.inline).onAppear(perform: loadTargets) } label: { settingsLabel("Daily Targets", "chart.pie", .pink) }
                    NavigationLink { NutrientTargetsEditor() } label: { settingsLabel("Nutrient Targets", "chart.bar.fill", .teal) }
                    NavigationLink { ScoreSettingsView() } label: { settingsLabel("Food Score", "checkmark.seal", .green) }
                }
                Section("Units") {
                    Picker(selection: prefs.$unit) {
                        ForEach(WeightUnit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    } label: { settingsLabel("Weight", "scalemass", .gray) }
                }
                healthSection
                reminderSection
                Section {
                    NavigationLink { BackupView() } label: { settingsLabel("Backup & Export", "externaldrive.fill", .blue) }
                    NavigationLink { MacSyncView() } label: { settingsLabel("Mac", "laptopcomputer", .gray) }
                } header: { Text("Your Data") } footer: {
                    Text("Your log is stored only on this iPhone. Save a backup so deleting the app doesn't lose it.")
                }
                Section {
                    NavigationLink { Form { foodSection }.keyboardDone().navigationTitle("Food Logging").navigationBarTitleDisplayMode(.inline) } label: { settingsLabel("Food Logging", "fork.knife", .orange) }
                    NavigationLink { Form { trendSection }.keyboardDone().navigationTitle("Weight Trend").navigationBarTitleDisplayMode(.inline) } label: { settingsLabel("Weight Trend", "chart.line.uptrend.xyaxis", .purple) }
                } header: { Text("Advanced") }
                #if DEBUG
                Section("Debug") {
                    NavigationLink { RingsPreviewScreen() } label: { settingsLabel("Ring Preview", "circle.circle", .gray) }
                    NavigationLink { WidgetGallery() } label: { settingsLabel("Widget Gallery", "rectangle.grid.2x2", .gray) }
                }
                #endif
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { commitGoal(); commitTargets(); dismiss() } } }
            .sheet(isPresented: $showGoalSetup, onDismiss: { loadGoal(); loadTargets() }) { GoalSetupView().tallSheet() }
            .onAppear { loadGoal(); loadTargets() }
            .onChange(of: prefs.alpha) { _, _ in refresh() }
            .onChange(of: prefs.pick) { _, _ in refresh() }
            .onChange(of: prefs.dampen) { _, _ in refresh() }
            .onChange(of: prefs.unit) { _, _ in loadGoal(); refresh() }
            .onChange(of: goalFocused) { _, f in if !f { commitGoal() } }
            .onChange(of: goalKind) { _, _ in commitGoal() }
        }
    }

    /// Every Settings row gets the same icon: the plain symbol in its colour, no square behind it.
    private func settingsLabel(_ title: String, _ symbol: String, _ tint: Color, destructive: Bool = false) -> some View {
        Label {
            Text(title).foregroundStyle(destructive ? Color.red : Color.primary)
        } icon: {
            Image(systemName: symbol).font(.callout.weight(.semibold)).foregroundStyle(tint)
                .frame(width: 30, height: 30)
        }
    }

    // MARK: sections

    private var goalSection: some View {
        Section {
            Picker("Goal", selection: $goalKind) {
                Text("None").tag(GoalKind?.none)
                Text("Lose").tag(GoalKind?.some(.lose))
                Text("Maintain").tag(GoalKind?.some(.maintain))
                Text("Gain").tag(GoalKind?.some(.gain))
            }.pickerStyle(.segmented)
            if let kind = goalKind, kind != .maintain {
                HStack {
                    Text("Goal weight")
                    Spacer()
                    TextField("0.0", text: $goalText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .focused($goalFocused).frame(width: goalFieldWidth).onSubmit(commitGoal)
                    Text(prefs.unit.rawValue).foregroundStyle(.secondary)
                }
            }
                    } header: { Text("Goal") } footer: {
            Text("Draws your goal line and the projected date on the weight chart. Use Goal & Plan for the weekly rate, calories and macros.")
        }
    }

    // MARK: energy profile

    private var profileAge: Double? { profileBirth == 0 ? nil : SeedProfile(sex: .male, birthDate: Date(timeIntervalSince1970: profileBirth), heightCm: 0, activity: .light).age(on: .now) }
    private var inches: Int { Int((profileHeightCm / 2.54).rounded()) }

    private var energyProfileSection: some View {
        Section {
            Picker("Sex", selection: $profileSex) {
                Text("Not set").tag("")
                ForEach(BiologicalSex.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            HStack {
                Text("Age"); Spacer()
                TextField("years", text: $ageText).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    .onChange(of: ageText) { _, t in
                        if let a = Double(t), (10...100).contains(a) { profileBirth = Date.now.addingTimeInterval(-(a + 0.5) * 365.25 * 86_400).timeIntervalSince1970 }
                    }
            }
            if prefs.unit == .lb {
                HStack {
                    Text("Height"); Spacer()
                    Picker("Feet", selection: Binding(get: { profileHeightCm > 0 ? inches / 12 : 5 }, set: { profileHeightCm = Double($0 * 12 + inches % 12) * 2.54 })) {
                        ForEach(3...7, id: \.self) { Text("\($0) ft").tag($0) }
                    }.labelsHidden()
                    Picker("Inches", selection: Binding(get: { profileHeightCm > 0 ? inches % 12 : 9 }, set: { profileHeightCm = Double((profileHeightCm > 0 ? inches / 12 : 5) * 12 + $0) * 2.54 })) {
                        ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                    }.labelsHidden()
                }
            } else {
                HStack {
                    Text("Height"); Spacer()
                    TextField("cm", value: $profileHeightCm, format: .number.precision(.fractionLength(0))).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
                    Text("cm").foregroundStyle(.secondary)
                }
            }
            Picker("Activity", selection: $profileActivity) {
                ForEach(ActivityLevel.allCases, id: \.self) { Text("\($0.title) · ×\($0.multiplier.formatted(.number.precision(.fractionLength(2))))").tag($0.rawValue) }
            }
            Button("Fill from Apple Health", systemImage: "heart.text.square") { Task { await fillProfile() } }.disabled(!health.isAvailable)
        } header: { Text("Energy Profile") } footer: {
            Text("Only seeds your expenditure estimate until you have 14+ complete days of food and weigh-ins; after that your own data takes over. \(EnergyProfile.load() == nil ? "Fill in all four to start." : "")")
        }
        .onAppear { if let a = profileAge { ageText = String(Int(a)) } }
    }

    private func fillProfile() async {
        let c = await health.characteristics()
        if let s = c.sex { profileSex = s.rawValue }
        if let b = c.birthDate { profileBirth = b.timeIntervalSince1970; ageText = String(Int(profileAge ?? 0)) }
        if let h = c.heightCm { profileHeightCm = h }
    }

    private var targetsSection: some View {
        Section {
            NumberRow(label: "Calories", text: $tKcal, unit: "kcal", tint: .calories)
            if let w = calorieWarning { Label(w.text, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(w.color) }
            NumberRow(label: "Protein", text: $tProtein, unit: "g", tint: .protein)
            NumberRow(label: "Carbs", text: $tCarbs, unit: "g", tint: .carbs)
            NumberRow(label: "Fat", text: $tFat, unit: "g", tint: .fat)
        } header: { Text("Daily Targets") } footer: {
            Text("What Food Log counts down from. Goal setup and weekly check-ins set these from your expenditure and goal; typing a number here overrides them.")
        }
    }

    private var foodSection: some View {
        Group {
            Section {
                ForEach(Meal.allCases, id: \.self) { m in
                    TextField(MealNames.defaultName(m), text: Binding(get: { mealNames[m] ?? "" }, set: { mealNames[m] = $0; MealNames.set($0, for: m) }))
                }
            } header: { Text("Meal Names") } footer: { Text("Rename the four meals. Clear a name to restore the default.") }
            if PhotoAnalysis.cloudEntitled {
                Section {
                    Toggle("Use Private Cloud Compute for hard photos", isOn: $photoCloud)
                } header: { Text("Photo Logging") } footer: {
                    Text("Photos are read on this iPhone by Apple Intelligence. When on, a photo it can't make sense of is retried with Apple's Private Cloud Compute model, which Apple says doesn't store or share the image. Off by default.")
                }
            }
            Section {
                TextField("Optional", text: $usdaKey).textInputAutocapitalization(.never).autocorrectionDisabled().font(.body.monospaced())
            } header: { Text("USDA FoodData Central Key") } footer: {
                Text(SharedStore.usdaKey.isEmpty ? "Free at api.data.gov/signup. Without one, USDA searches use a shared demo key that is rate-limited. Open Food Facts needs no key." : usdaKey.isEmpty ? "Using the key this build was made with. Type one here to use it instead." : "Using this key.")
            }
            FoodDataSourcesSection()
        }
    }

    private var trendSection: some View {
        Section {
            VStack(alignment: .leading) {
                HStack { Text("Smoothing"); Spacer(); Text(prefs.alpha.formatted(.number.precision(.fractionLength(2)))).foregroundStyle(.secondary) }
                Slider(value: prefs.$alpha, in: 0.02...0.3, step: 0.01).tint(.purple)
            }
            Button("Reset to default (0.10)") { prefs.alpha = TrendWeight.defaultAlpha }.disabled(prefs.alpha == TrendWeight.defaultAlpha)
            Picker("Several weigh-ins in a day", selection: prefs.$pick) {
                Text("Earliest").tag(DailyPick.earliest)
                Text("Average").tag(DailyPick.average)
                Text("Latest").tag(DailyPick.latest)
            }
            Toggle("Dampen outliers", isOn: prefs.$dampen)
        } header: { Text("Trend Weight") } footer: {
            Text("Lower smoothing is steadier but slower to react. Dampening stops a one-day water or salt spike from dragging the trend; the raw weigh-in still shows on the chart.")
        }
    }

    private var healthSection: some View {
        Section {
            if !health.isAvailable {
                Text("Health isn't available on this device.").foregroundStyle(.secondary)
            } else if !healthOn {
                Button { Task { await connect() } } label: { settingsLabel("Connect Apple Health", "heart.fill", .pink) }.disabled(busy)
            } else {
                Button { Task { await sync() } } label: { settingsLabel("Import from Health Now", "arrow.down.heart.fill", .pink) }.disabled(busy)
                Toggle(isOn: $writeNutrition) { settingsLabel("Save Logged Food to Health", "square.and.arrow.up.fill", .pink) }
                if importModel.isRunning {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Importing nutrition history…").font(.subheadline)
                        ProgressView(value: importModel.progress).tint(.pink)
                    }
                } else {
                    Button { HealthImportModel.shared.start(context: context) } label: {
                        settingsLabel(importModel.isDone ? "Re-scan Health Nutrition" : "Import Health Nutrition History", "square.and.arrow.down.fill", .pink)
                    }
                }
                Button { Task { try? await health.requestAuthorization() } } label: { settingsLabel("Review Health Access", "checklist", .pink) }
                Button(role: .destructive) { healthOn = false; status = "" } label: { settingsLabel("Disconnect", "heart.slash.fill", .red, destructive: true) }
            }
            if ActivityRingsModel.shared.isAvailable {
                Button { Task { await ActivityRingsModel.shared.requestAccess() } } label: { settingsLabel("Show Activity Rings on Summary", "circle.circle", .pink) }
            }
            if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("Apple Health") } footer: {
            Text("Reads weight, body composition, steps and past nutrition. \"Show Activity Rings\" adds your Fitness rings to Summary (it asks for activity access, and only shows what Health returns). Saves your weigh-ins and logged food back to Health. Entries this app wrote are never imported again.")
        }
    }

    private var reminderSection: some View {
        Section {
            Toggle(isOn: Binding(get: { reminderOn }, set: { setReminder($0) })) { settingsLabel("Weigh-in Reminder", "bell.fill", .red) }
            if reminderOn {
                DatePicker("Time", selection: Binding(
                    get: { Calendar.current.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: .now) ?? .now },
                    set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); reminderMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 30); refresh() }),
                    displayedComponents: .hourAndMinute)
            }
            if !reminderNote.isEmpty { Text(reminderNote).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("Reminders") } footer: {
            Text("Skipped on days you've already weighed in.")
        }
    }

    // MARK: actions

    private func loadTargets() {
        guard let t = targets.baseTarget(on: .now) else { return }
        tKcal = NumFmt.amount(t.kcal); tProtein = NumFmt.amount(t.protein); tCarbs = NumFmt.amount(t.carbs); tFat = NumFmt.amount(t.fat)
    }

    /// Saves the targets you typed, as of today. Calories are accepted down to 900 (never lower) with a warning below the coach floor;
    /// a number below the floor starts aggressive mode (a 7-day cap, never extended automatically).
    private func commitTargets() {
        guard let k = parseNumber(tKcal), k > 0 else { return }
        let p = parseNumber(tProtein) ?? 0, c = parseNumber(tCarbs) ?? 0, f = parseNumber(tFat) ?? 0
        if let cur = targets.baseTarget(on: .now), cur.kcal == max(k, 900), cur.protein == p, cur.carbs == c, cur.fat == f { return }
        TargetWriter.writeManual(kcal: k, protein: p, carbs: c, fat: f, coachFloor: StrategyStore.coachFloor, context: context)
        if let cur = targets.baseTarget(on: .now), cur.kcal < 900 { cur.kcal = 900 }
        loadTargets()
    }

    /// The warning shown under the calories field.
    private var calorieWarning: (text: String, color: Color)? {
        guard let k = parseNumber(tKcal), k > 0 else { return nil }
        let check = ManualTarget.check(k, coachFloor: StrategyStore.coachFloor)
        switch check.level {
        case .ok: return nil
        case .raisedToMinimum: return ("900 kcal is the lowest this app allows. It will be saved as 900.", .red)
        case .belowCoachFloor:
            return ("Below the \(NumFmt.grouped(StrategyStore.coachFloor)) kcal coach floor (the higher of 1,200 and 75% of your estimated BMR). Allowed as a short-term aggressive cut: a 7-day counter starts, and check-ins won't extend it.", .orange)
        }
    }

    private func refresh() { Task { await AppRefresh.weightsChanged(context) } }

    private func setReminder(_ on: Bool) {
        Task {
            if on, !(await Reminders.requestPermission()) {
                reminderOn = false; reminderNote = "Notifications are off for this app. Turn them on in iOS Settings."
                return
            }
            reminderOn = on; reminderNote = ""
            await Reminders.refresh(context: context)
        }
    }

    private func loadGoal() {
        let g = goals.first
        goalKind = g?.kind
        goalText = g.map { prefs.unit.fromKg($0.goalKg).formatted(.number.precision(.fractionLength(1)).grouping(.never)) } ?? ""
    }

    /// Saves the goal. Weight comes from the field; "maintain" holds the current trend weight.
    private func commitGoal() {
        guard let kind = goalKind else {
            goals.forEach { $0.isActive = false }; try? context.save(); refresh(); return
        }
        let trend = TrendWeight.compute(weights.map { WeighIn(date: $0.date, kg: $0.kg) }, config: prefs.config).last?.trendKg
        let typed = Double(goalText.replacingOccurrences(of: ",", with: ".")).map { prefs.unit.toKg($0) }
        let goalKg: Double
        switch kind {
        case .maintain: guard let trend else { return }; goalKg = goals.first?.kind == .maintain ? goals.first!.goalKg : trend
        default: guard let typed, (20...400).contains(typed) else { return }; goalKg = typed
        }
        if let g = goals.first {
            g.kind = kind; g.goalKg = goalKg
        } else {
            context.insert(Goal(kind: kind, startKg: trend ?? goalKg, goalKg: goalKg, rateKgPerWeek: 0))
        }
        try? context.save()
        refresh()
    }

    private func connect() async {
        busy = true; defer { busy = false }
        do {
            try await health.requestAuthorization()
            healthOn = true
            await sync()
        } catch { status = error.localizedDescription }
    }

    private func sync() async {
        busy = true; defer { busy = false }
        do {
            let n = try await WeightLog.importFromHealth(context: context, health: health)
            status = n == 0 ? "Up to date." : "Imported \(n) weigh-in\(n == 1 ? "" : "s")."
            refresh()
        } catch { status = error.localizedDescription }
    }
}

/// Where the food data comes from: the bundled databases (with their licences) and the online ones.
private struct FoodDataSourcesSection: View {
    @State private var sources: [BundledSource] = []
    var body: some View {
        Section {
            ForEach(sources, id: \.detail) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name)
                    Text("\(s.detail). \(s.license).").font(.footnote).foregroundStyle(.secondary)
                    if let url = URL(string: s.url) { Link(url.host() ?? s.url, destination: url).font(.footnote) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Open Food Facts")
                Text(sources.contains { $0.name == "Open Food Facts" }
                     ? "Products not in the database above are looked up online and saved on this iPhone. © Open Food Facts contributors, Open Database License."
                     : "Looked up online and saved on this iPhone only. © Open Food Facts contributors, Open Database License.").font(.footnote).foregroundStyle(.secondary)
            }
        } header: { Text("Food Data") } footer: {
            Text("Search works offline from the foods on this iPhone: the bundled databases plus every food you have looked up before.")
        }
        .task { sources = await FoodSearchHub.shared.engine.index?.sources ?? [] }
    }
}

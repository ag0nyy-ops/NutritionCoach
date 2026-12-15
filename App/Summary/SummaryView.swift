import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// Where a Summary card goes. Every card pushes a detail page (tab bar hidden, like Apple Health); none jumps to a tab.
enum SummaryRoute: Hashable { case weight, calories, protein, carbs, fat, macros, energy, activity, bodyFat, leanMass
    case nutrients, electrolytes, keyMinerals, vitamins
    #if DEBUG
    case expenditureDebug, ringsPreview
    #endif
}

struct SummaryView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(sort: \LogEntry.timestamp, order: .reverse) private var allEntries: [LogEntry]
    @Query(sort: \BodyMetricEntry.date) private var metrics: [BodyMetricEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @Query private var statuses: [DayStatus]
    @Environment(\.modelContext) private var context
    private var expenditure = ExpenditureModel.shared
    private var ringsActivity = ActivityRingsModel.shared
    @State private var cards: [SummaryCardConfig] = {
        #if DEBUG
        if DebugLaunch.flag("summaryLayoutAll") { return SummaryLayout.allCards() }          // `-summaryLayoutAll YES`: every card, for tests and screenshots (not saved)
        #endif
        StrategyStore.addNutrientCardsOnce()
        StrategyStore.addLimitsCardOnce()
        return StrategyStore.summaryCards
    }()
    @State private var editMode: EditMode = {
        #if DEBUG
        if DebugLaunch.flag("summaryEdit") { return .active }          // `-summaryEdit YES`: open in edit mode (screenshots)
        #endif
        return .inactive
    }()
    @State private var showAddCard = false
    private var prefs = TrendPrefs()
    @AppStorage(SettingsKey.healthEnabled, store: SharedStore.defaults) private var healthOn = false
    @State private var activity: DayActivity?
    @State private var drinks: DayDrinks?
    @AppStorage(SettingsKey.showHighlights, store: SharedStore.defaults) private var showHighlights = true
    /// Watched so the nutrient cards redraw after a target is edited.
    @AppStorage(SettingsKey.nutrientTargets, store: SharedStore.defaults) private var nutrientTargetsJSON = ""
    #if DEBUG
    @State private var path: [SummaryRoute] = DebugLaunch.route.map { [$0] } ?? []
    @State private var showSettings = DebugLaunch.flag("openSettings")
    #else
    @State private var path: [SummaryRoute] = []
    @State private var showSettings = false
    #endif
    @Query(filter: #Predicate<Goal> { $0.isActive }) private var activeGoals: [Goal]
    @AppStorage(SettingsKey.onboardingDone, store: SharedStore.defaults) private var onboardingDone = false
    @State private var showGoalSetup = false
    @Namespace private var zoom
    @State private var showAddWeight = false
    @State private var showAddBodyFat = false

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var todays: [LogEntry] { allEntries.filter { $0.day == today } }
    /// What the rings show. Debug flags `-ringsDemo` / `-ringsOver` display made-up totals (display only, nothing is written) to check the card on a device.
    private var ringTotals: Nutrition {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "ringsDemo") { return Nutrition(kcal: 1482, protein: 128, carbs: 136, fat: 38) }
        if UserDefaults.standard.bool(forKey: "ringsOver") { return Nutrition(kcal: 2816, protein: 243, carbs: 259, fat: 72) }
        #endif
        return todays.totals
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if editMode.isEditing { editList.environment(\.editMode, $editMode) } else {
                    ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Spacing.cardGap) {
                            AggressiveBannerHost()
                            // Health's Summary: "Pinned" with a plain Edit beside it, instead of an Edit button up in the toolbar
                            pinnedHeader
                            let rows = SummaryLayout.rows(visibleCards)
                            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                                HStack(alignment: .top, spacing: Theme.Spacing.cardGap) {
                                    ForEach(row) { c in cardView(c).frame(maxWidth: .infinity) }
                                    if row.count == 1, row[0].size == .small { Color.clear.frame(maxWidth: .infinity) }          // a lone small card keeps half a row
                                }
                                .fixedSize(horizontal: false, vertical: row.count > 1)
                                if i == 0, activeGoals.isEmpty && !onboardingDone { setupCard }          // below the first card, not the first thing on the screen
                            }
                            if rows.isEmpty, activeGoals.isEmpty && !onboardingDone { setupCard }
                            if showHighlights { SummaryHighlights(entries: allEntries, targets: targets) }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, Theme.Spacing.screenMargin)
                    }
                    #if DEBUG
                    .task { if DebugLaunch.scrollTo == "energy" { try? await Task.sleep(for: .seconds(1.5)); proxy.scrollTo("energy", anchor: .center) } }
                    #endif
                    }
                }
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            .healthPage()
            .navigationTitle("Summary")
            .onChange(of: cards) { _, new in StrategyStore.summaryCards = new }
            .sheet(isPresented: $showAddCard) { AddSummaryCardSheet(available: SummaryLayout.available(excluding: cards)) { kind in addCard(kind) } }
            .toolbar {
                if editMode.isEditing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { withAnimation(.smooth) { editMode = .inactive } }.fontWeight(.semibold)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // a pull-down menu: the system's pattern for a "+" that offers a few things to add
                    Menu {
                        Button("Food", systemImage: "fork.knife") { router.presentAdd() }
                        Button("Weight", systemImage: "scalemass") { showAddWeight = true }
                        Button("Body Fat", systemImage: "percent") { showAddBodyFat = true }
                    } label: { Label("Add", systemImage: "plus") }.tint(.primary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Profile and Settings", systemImage: "person.crop.circle") { showSettings = true }.tint(.primary)
                }
            }
            .navigationDestination(for: SummaryRoute.self) { route in
                Group { switch route {
                case .weight: WeightDetailScreen()
                case .calories: NutritionRingsDetailScreen(metric: .calories)
                case .protein: NutritionRingsDetailScreen(metric: .protein)
                case .carbs: NutritionRingsDetailScreen(metric: .carbs)
                case .fat: NutritionRingsDetailScreen(metric: .fat)
                case .macros: NutritionDayScreen(day: today)
                case .energy: ExpenditureScreen()
                case .activity: ActivityDetailScreen(kind: .steps)
                case .bodyFat: MetricDetailScreen(kind: .bodyFat)
                case .leanMass: MetricDetailScreen(kind: .leanMass)
                case .nutrients: NutrientDetailScreen(group: nil, day: today)
                case .electrolytes: NutrientDetailScreen(group: .electrolytes, day: today)
                case .keyMinerals: NutrientDetailScreen(group: .keyMinerals, day: today)
                case .vitamins: NutrientDetailScreen(group: .vitamins, day: today)
                #if DEBUG
                case .expenditureDebug: ExpenditureDebugView()
                case .ringsPreview: RingsPreviewScreen()
                #endif
                } }
                .modifier(ZoomIfSource(route: route, zoom: zoom))
            }
            .task { ringsActivity.start() }
            .onDisappear { ringsActivity.stop() }
            .sheet(isPresented: $showSettings, onDismiss: { Task { await expenditure.refresh(context); ringsActivity.start() } }) { SettingsView().tallSheet() }
            .sheet(isPresented: $showGoalSetup, onDismiss: { Task { await expenditure.refresh(context) } }) { GoalSetupView().tallSheet() }
            .sheet(isPresented: $showAddWeight) { AddWeightSheet().shortSheet() }
            .sheet(isPresented: $showAddBodyFat) { MetricAddSheet(kind: .bodyFat).shortSheet() }
            .task(id: "\(allEntries.count)-\(targets.count)-\(weights.count)-\(metrics.count)-\(statuses.filter(\.isComplete).count)-\(scenePhase == .active)") {
                if scenePhase == .active { await expenditure.refresh(context); WidgetSnapshotWriter.write(context: context) }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active, healthOn else { return }
                activity = await HealthWeightStore().activity(on: .now)
            }
        }
    }

    /// First launch: a quiet card, never a blocking screen. Dismissable, and the same setup is always in Plan and Settings.
    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Set Up Your Plan", systemImage: "target").font(.headline).foregroundStyle(Color.actionGreen)
            Text("Three short steps give you a calorie target and a starting estimate. You can skip this and log food right away.").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button { showGoalSetup = true } label: { Text("Set Up").frame(maxWidth: .infinity) }.buttonStyle(.healthPrimary)
                Button { onboardingDone = true } label: { Text("Not Now").frame(maxWidth: .infinity) }.buttonStyle(.healthSecondary)
            }
            .controlSize(.large)
        }
        .foodCard()
    }

    private var pinnedHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Pinned").font(Theme.Typography.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Edit") { withAnimation(.smooth) { editMode = .active } }
                .font(.body).foregroundStyle(.tint)
                .frame(minWidth: Theme.Spacing.rowMinHeight, minHeight: Theme.Spacing.rowMinHeight).contentShape(Rectangle())
        }
        .padding(.horizontal, Theme.Spacing.md).padding(.top, Theme.Spacing.xs)          // 16 + the page's 16 = the card text edge
    }

    // MARK: layout

    /// Cards whose data isn't there are not in the layout at all (Activity rings without Health data, Steps without Health).
    private var visibleCards: [SummaryCardConfig] {
        cards.filter { c in
            switch c.kind {
            case .activityRings: ringsActivity.summary != nil
            case .stepsAndEnergy: healthOn && (activity.map { !$0.isEmpty } ?? false)
            case .waterCaffeine: healthOn
            default: true
            }
        }
    }

    @ViewBuilder private func cardView(_ c: SummaryCardConfig) -> some View {
        switch c.kind {
        case .rings:
            RingsCard(eaten: ringTotals, target: targets.current(on: today), onOpen: { path.append($0.route) }, onLog: { router.presentAdd() })
                .matchedTransitionSource(id: SummaryRoute.calories, in: zoom)
        case .activityRings: if let a = ringsActivity.summary { ActivityRingsCard(summary: a) }
        case .trendWeight: if c.size == .small { weightTile } else { weightCard }
        case .expenditure: Group { if c.size == .small { energyTile } else { energyCard } }.id("energy")
        case .bodyFat: NavigationLink(value: SummaryRoute.bodyFat) { bodyTile(.bodyFat, wide: c.size == .wide) }.matchedTransitionSource(id: SummaryRoute.bodyFat, in: zoom)
        case .leanMass: NavigationLink(value: SummaryRoute.leanMass) { bodyTile(.leanMass, wide: c.size == .wide) }.matchedTransitionSource(id: SummaryRoute.leanMass, in: zoom)
        case .stepsAndEnergy: if c.size == .small { activityTile } else { activityCard }
        case .weightAndBody: combinedCard
        case .caloriesLeft: caloriesLeftCard(wide: c.size == .wide)
        case .protein: macroCard(.protein, wide: c.size == .wide)
        case .carbs: macroCard(.carbs, wide: c.size == .wide)
        case .fat: macroCard(.fat, wide: c.size == .wide)
        case .waterCaffeine: drinksCard(wide: c.size == .wide)
        case .mealsToday: mealsCard
        case .limits:
            let sum = NutrientMath.sum(todays.map(\.panel))
            let _ = nutrientTargetsJSON
            LimitsCard(amounts: sum.values, partial: sum.partial, targets: NutrientTargetStore.targets())
        case .electrolytes, .keyMinerals, .vitamins:
            if let g = c.kind.nutrientGroup {
                let sum = NutrientMath.sum(todays.map(\.panel))
                let _ = nutrientTargetsJSON
                NutrientGroupCard(group: g, amounts: sum.values, partial: sum.partial, targets: NutrientTargetStore.targets())
            }
        }
    }

    /// Edit mode: reorder, delete, resize, add.
    private var editList: some View {
        List {
            Section {
                ForEach($cards) { $c in
                    HStack(spacing: 12) {
                        Image(systemName: c.kind.symbol).frame(width: 28).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 1) { Text(c.kind.title); Text(c.kind.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                        Spacer(minLength: 4)
                        if SummaryLayout.allowedSizes(c.kind).count > 1 {
                            Picker("Size", selection: $c.size) { ForEach(SummaryLayout.allowedSizes(c.kind), id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.menu).labelsHidden()
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { cards.removeAll { $0.id == c.id } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                .onMove { cards.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { cards.remove(atOffsets: $0) }
            } footer: { Text("Drag to reorder, swipe or tap the minus to remove. The size menu makes a card a half-width tile or full width; two tiles in a row share it.") }
            Section {
                Button("Add Card", systemImage: "plus.circle.fill") { showAddCard = true }.disabled(SummaryLayout.available(excluding: cards).isEmpty)
                Button("Reset to Default Layout", systemImage: "arrow.counterclockwise") { cards = SummaryLayout.defaultCards(); showHighlights = true }
            }
            Section {
                Toggle("Show Highlights", isOn: $showHighlights)
            } footer: { Text("The trends under your cards, like your protein streak and weekly average.") }
        }
    }

    private func addCard(_ kind: SummaryCardKind) {
        guard !cards.contains(where: { $0.kind == kind }) else { return }
        if kind == .activityRings { Task { await ringsActivity.requestAccess() } }          // a system sheet, because you asked for this card
        cards.append(SummaryCardConfig(kind: kind))
    }

    /// 2 x 2: trend weight with its sparkline, then body fat and lean mass side by side.
    @ViewBuilder private var combinedCard: some View {
        let series = MetricSeries(entries: weights, config: prefs.config)
        NavigationLink(value: SummaryRoute.weight) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label { Text("Weight & Body") } icon: { Image(systemName: "square.grid.2x2.fill").frame(width: 26) }.font(.headline).foregroundStyle(.purple)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if let latest = series.latest {
                    valueAndSparkline(series) {
                        BigValue(value: Fmt.weight(latest.trendKg, prefs.unit), unit: prefs.unit.rawValue, size: 36)
                        Text(rateText(series, prefs.unit)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else { Text("Log your first weigh-in to start your trend.").font(.footnote).foregroundStyle(.secondary) }
                HStack(spacing: 12) { combinedStat(.bodyFat); combinedStat(.leanMass) }
            }
            .foodCard()
        }.matchedTransitionSource(id: SummaryRoute.weight, in: zoom)
    }

    private func combinedStat(_ kind: MetricKind) -> some View {
        let spec = MetricSpec(kind: kind)
        let rows = metrics.filter { $0.kind == (kind == .bodyFat ? BodyMetric.bodyFat : .leanMass) }
        let series = MetricSeries(values: rows.map { ($0.date, $0.value) }, config: spec.trendConfig(prefs.config))
        return VStack(alignment: .leading, spacing: 2) {
            Label(spec.title, systemImage: spec.symbol).font(.caption.weight(.semibold)).foregroundStyle(kind == .leanMass ? Color.cyan : spec.tint).lineLimit(1)
            if let last = series.latest { BigValue(value: spec.format(last.trendKg, prefs.unit), unit: spec.unitLabel(prefs.unit), size: 24) }
            else { Text("No readings").font(.subheadline).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
    }

    // MARK: trends

    @ViewBuilder private var weightCard: some View {
        let series = MetricSeries(entries: weights, config: prefs.config)
        if let latest = series.latest {
            let unit = prefs.unit
            NavigationLink(value: SummaryRoute.weight) {
                SummaryCard(title: "Trend Weight", symbol: "scalemass.fill", tint: .purple,
                            trailing: weights.last?.date.formatted(date: .omitted, time: .shortened)) {
                    valueAndSparkline(series) {
                        BigValue(value: Fmt.weight(latest.trendKg, unit), unit: unit.rawValue, size: 38)
                        Text(rateText(series, unit)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }.matchedTransitionSource(id: SummaryRoute.weight, in: zoom)
        } else {
            Button { showAddWeight = true } label: {
                SummaryCard(title: "Trend Weight", symbol: "scalemass.fill", tint: .purple, trailing: nil, chevron: false) {
                    Text("Log your first weigh-in to start your trend.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// The weight and its rate with the sparkline beside them, or the sparkline full width underneath when the weight and the rate wouldn't fit
    /// beside it at full size (bigger text, Bold Text, Display Zoom).
    private func valueAndSparkline<V: View>(_ series: MetricSeries, @ViewBuilder value: () -> V) -> some View {
        let value = VStack(alignment: .leading, spacing: 2) { value() }
        let spark = Sparkline(points: Array(series.all.suffix(15)))
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 12) { value.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 0); spark.frame(width: 110, height: 44) }
            VStack(alignment: .leading, spacing: 10) { value; spark.frame(height: 44).frame(maxWidth: .infinity) }
        }
    }

    private func rateText(_ s: MetricSeries, _ unit: WeightUnit) -> String {
        guard let r = s.rateKg else { return "Not enough data for a rate yet" }
        let v = unit.fromKg(abs(r)).formatted(.number.precision(.fractionLength(1)))
        return abs(r) < TrendWeight.steadyKgPerWeek ? "Steady · 14-day rate" : "\(r < 0 ? "Down" : "Up") \(v) \(unit.rawValue)/wk · 14-day rate"
    }

    /// Eaten today against the adaptive expenditure estimate (from your intake and weight trend; never the watch's number).
    @ViewBuilder private var energyCard: some View {
        let eaten = todays.totals.kcal
        if let r = expenditure.latest, let e = r.smoothed {
            NavigationLink(value: SummaryRoute.energy) {
                SummaryCard(title: "Energy Balance", symbol: "flame.fill", tint: Theme.Palette.activity, trailing: r.state == .adaptive ? "\(r.confidence.level.title) confidence" : "Starting estimate") {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) { balanceOrDash(eaten, e); Spacer(minLength: 8); expenditureValue(e) }
                        VStack(alignment: .leading, spacing: 6) { balanceOrDash(eaten, e); expenditureValue(e) }
                    }
                    Text(eaten < 1 ? "Log food to see your balance" : "\(NumFmt.grouped(eaten)) eaten today").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }.matchedTransitionSource(id: SummaryRoute.energy, in: zoom)
        } else {
            Button { if expenditure.loaded { path.append(.energy) } } label: {
                SummaryCard(title: "Energy Balance", symbol: "flame.fill", tint: Theme.Palette.activity, trailing: nil, chevron: expenditure.loaded) {
                    Text(expenditure.loaded ? "Add your height, age and sex to start your expenditure estimate." : "Working out your expenditure…")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Before anything is logged the "balance" would just be minus the whole day's expenditure: show a dash instead of a scary number.
    @ViewBuilder private func balanceOrDash(_ eaten: Double, _ e: Double) -> some View {
        if eaten < 1 { BigValue(value: "—", unit: "kcal", size: 34) } else { balance(eaten - e) }
    }
    private func balance(_ v: Double) -> some View { BigValue(value: Fmt.signed(v, digits: 0).replacingOccurrences(of: "+", with: ""), unit: "kcal", size: 34) }
    private func expenditureValue(_ e: Double) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(NumFmt.grouped(e)).font(Theme.Typography.metricMedium).foregroundStyle(Theme.Palette.activity)
            Text("expenditure").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var activityCard: some View {
        if healthOn, let a = activity, !a.isEmpty {
            NavigationLink(value: SummaryRoute.activity) {
                SummaryCard(title: "Steps & Active Energy", symbol: "figure.walk", tint: Theme.Palette.activity, trailing: "Today") {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 24) {
                            BigValue(value: NumFmt.grouped(a.steps), unit: "steps", size: 30).fixedSize()
                            BigValue(value: NumFmt.grouped(a.activeKcal), unit: "kcal", size: 30).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            BigValue(value: NumFmt.grouped(a.steps), unit: "steps", size: 30)
                            BigValue(value: NumFmt.grouped(a.activeKcal), unit: "kcal", size: 30)
                        }
                    }
                }
            }.matchedTransitionSource(id: SummaryRoute.activity, in: zoom)
        }
    }

    private func bodyTile(_ kind: MetricKind, wide: Bool = false) -> AnyView {
        let spec = MetricSpec(kind: kind)
        let metric: BodyMetric = kind == .bodyFat ? .bodyFat : .leanMass
        let rows = metrics.filter { $0.kind == metric }
        let empty = AnyView(
            VStack(alignment: .leading, spacing: 4) {
                tileTitle(spec, kind)
                Text("No readings yet").font(.subheadline).foregroundStyle(.secondary)
                Text("Tap to add one").font(.footnote).foregroundStyle(.tertiary)
            }
            .foodCard(padding: 14, fillHeight: true)
        )
        guard !rows.isEmpty else { return empty }
        let series = MetricSeries(values: rows.map { ($0.date, $0.value) }, config: spec.trendConfig(prefs.config))
        guard let last = series.latest else { return empty }
        let delta = TrendWeight.change(series.all, days: 90).map { spec.formatDelta($0.kg, prefs.unit) + " · 3 mo" } ?? "—"
        return AnyView(
            VStack(alignment: .leading, spacing: 4) {
                tileTitle(spec, kind)
                BigValue(value: spec.format(last.trendKg, prefs.unit), unit: spec.unitLabel(prefs.unit), size: 30)
                Text(delta).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foodCard(padding: 14, fillHeight: true)
        )
    }

    // MARK: tiles

    /// A half-width card: the title row, then whatever the card shows. Fills the row's height so two tiles side by side line up.
    private func tile<Content: View>(_ title: String, symbol: String, tint: Color, chevron: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
                Spacer(minLength: 0)
                if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            content()
        }
        .foodCard(padding: 14, fillHeight: true)
    }

    @ViewBuilder private var weightTile: some View {
        let series = MetricSeries(entries: weights, config: prefs.config)
        if let latest = series.latest {
            NavigationLink(value: SummaryRoute.weight) {
                tile("Weight", symbol: "scalemass.fill", tint: .purple) {
                    BigValue(value: Fmt.weight(latest.trendKg, prefs.unit), unit: prefs.unit.rawValue, size: 30)
                    Text(rateText(series, prefs.unit).replacingOccurrences(of: " · 14-day rate", with: ""))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }.matchedTransitionSource(id: SummaryRoute.weight, in: zoom)
        } else {
            Button { showAddWeight = true } label: {
                tile("Weight", symbol: "scalemass.fill", tint: .purple, chevron: false) {
                    Text("No weigh-ins yet").font(.subheadline).foregroundStyle(.secondary)
                    Text("Tap to add one").font(.footnote).foregroundStyle(.tertiary)
                }
            }
        }
    }

    @ViewBuilder private var energyTile: some View {
        let eaten = todays.totals.kcal
        if let e = expenditure.latest?.smoothed {
            NavigationLink(value: SummaryRoute.energy) {
                tile("Expenditure", symbol: "flame.fill", tint: Theme.Palette.activity) {
                    BigValue(value: NumFmt.grouped(e), unit: "kcal", size: 30)
                    Text(eaten < 1 ? "Nothing eaten yet" : "\(Fmt.signed(eaten - e, digits: 0).replacingOccurrences(of: "+", with: "")) balance")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }.matchedTransitionSource(id: SummaryRoute.energy, in: zoom)
        } else {
            Button { if expenditure.loaded { path.append(.energy) } } label: {
                tile("Expenditure", symbol: "flame.fill", tint: Theme.Palette.activity, chevron: expenditure.loaded) {
                    Text(expenditure.loaded ? "Needs your height, age and sex" : "Working it out…").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var activityTile: some View {
        if healthOn, let a = activity, !a.isEmpty {
            NavigationLink(value: SummaryRoute.activity) {
                tile("Steps", symbol: "figure.walk", tint: Theme.Palette.activity) {
                    BigValue(value: NumFmt.grouped(a.steps), unit: "steps", size: 30)
                    Text("\(NumFmt.grouped(a.activeKcal)) active kcal").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }.matchedTransitionSource(id: SummaryRoute.activity, in: zoom)
        }
    }

    /// What's left of today's calorie target. Opens the calorie detail, like the calorie ring.
    private func caloriesLeftCard(wide: Bool) -> some View {
        let eaten = ringTotals.kcal
        let target = targets.current(on: today)?.kcal
        let left = target.map { $0 - eaten }
        let over = (left ?? 0) < 0
        let tint = over ? Theme.Palette.caloriesOver : Theme.Palette.calories
        let title = over ? "Calories Over" : "Calories Left"
        let value = left.map { NumFmt.grouped(abs($0)) } ?? "—"
        let note = target.map { "\(NumFmt.grouped(eaten)) of \(NumFmt.grouped($0)) eaten" } ?? "Set up your plan for a target"
        let fraction = target.map { $0 > 0 ? min(1, eaten / $0) : 0 } ?? 0
        return NavigationLink(value: SummaryRoute.calories) {
            if wide {
                SummaryCard(title: title, symbol: "flame.fill", tint: tint, trailing: "Today") {
                    HStack(alignment: .firstTextBaseline) {
                        BigValue(value: value, unit: "kcal", size: 34)
                        Spacer(minLength: 8)
                        Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    ProgressView(value: fraction).tint(tint)
                }
            } else {
                tile(title, symbol: "flame.fill", tint: tint) {
                    BigValue(value: value, unit: "kcal", size: 30)
                    Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    ProgressView(value: fraction).tint(tint).padding(.top, 2)
                }
            }
        }
        .accessibilityLabel(left.map { "\(title), \(NumFmt.grouped(abs($0))) kilocalories, \(note)" } ?? "\(title), \(note)")
    }

    /// One macro against its target, in the ring's colour and symbol. Opens that macro's detail.
    private func macroCard(_ m: RingMetric, wide: Bool) -> some View {
        let v = m.value(ringTotals)
        let t = m.target(targets.current(on: today))
        let note = t.map { $0 - v >= 0 ? "\(NumFmt.grouped($0 - v)) g left of \(NumFmt.grouped($0))" : "\(NumFmt.grouped(v - $0)) g over \(NumFmt.grouped($0))" } ?? "No target yet"
        let fraction = t.map { $0 > 0 ? min(1, v / $0) : 0 } ?? 0
        return NavigationLink(value: m.route) {
            if wide {
                SummaryCard(title: m.title, symbol: m.glyph, tint: m.color, trailing: "Today") {
                    HStack(alignment: .firstTextBaseline) {
                        BigValue(value: NumFmt.grouped(v), unit: "g", size: 34)
                        Spacer(minLength: 8)
                        Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    ProgressView(value: fraction).tint(m.color)
                }
            } else {
                tile(m.title, symbol: m.glyph, tint: m.color) {
                    BigValue(value: NumFmt.grouped(v), unit: "g", size: 30)
                    Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    ProgressView(value: fraction).tint(m.color).padding(.top, 2)
                }
            }
        }
        .accessibilityLabel("\(m.title), \(NumFmt.grouped(v)) grams, \(note)")
    }

    /// Water and caffeine logged anywhere today (Liquid, this app's foods, other apps), read from Health. US units follow the weight unit.
    private func drinksCard(wide: Bool) -> some View {
        let us = prefs.unit == .lb
        let water = drinks.map { us ? NumFmt.grouped($0.waterMl / 29.5735) : NumFmt.grouped($0.waterMl) } ?? "—"
        let waterUnit = us ? "fl oz" : "mL"
        let caffeine = drinks.map { NumFmt.grouped($0.caffeineMg) } ?? "—"
        return Group {
            if wide {
                SummaryCard(title: "Water & Caffeine", symbol: "waterbottle.fill", tint: Theme.Palette.water, trailing: "Today", chevron: false) {
                    HStack(alignment: .firstTextBaseline, spacing: 24) {
                        BigValue(value: water, unit: waterUnit, size: 30)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(caffeine).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit().foregroundStyle(Theme.Palette.caffeine)
                            Text("mg caffeine").font(.system(.headline, design: .rounded, weight: .semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                }
            } else {
                tile("Water", symbol: "waterbottle.fill", tint: Theme.Palette.water, chevron: false) {
                    BigValue(value: water, unit: waterUnit, size: 30)
                    Text("\(caffeine) mg caffeine").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .task(id: scenePhase) {
            guard scenePhase == .active, healthOn else { return }
            drinks = await HealthWeightStore().drinks(on: .now)
        }
    }

    /// Today's meals with their calories; each row has its own add button, and the title opens the day's full breakdown.
    private var mealsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { path.append(.macros) } label: {
                HStack {
                    Label { Text("Meals Today") } icon: { Image(systemName: "fork.knife").frame(width: 26) }.font(.headline).foregroundStyle(Theme.Palette.calories).lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(NumFmt.grouped(ringTotals.kcal)) kcal").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            ForEach(Meal.allCases, id: \.self) { meal in
                let items = todays.filter { $0.meal == meal }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(meal.name).font(.subheadline.weight(.semibold))
                        Text(items.isEmpty ? "Nothing logged" : (items.count == 1 ? "1 item" : "\(items.count) items")).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if !items.isEmpty { Text("\(NumFmt.grouped(items.totals.kcal)) kcal").font(.subheadline).monospacedDigit() }
                    Button { router.presentAdd(meal: meal) } label: {
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.actionGreen)
                            .frame(minWidth: Theme.Spacing.rowMinHeight, minHeight: Theme.Spacing.rowMinHeight)
                    }
                    .accessibilityLabel("Add to \(meal.name)")
                }
            }
        }
        .foodCard()
    }

    /// The same title row as the other cards: coloured symbol and name, a chevron at the end.
    private func tileTitle(_ spec: MetricSpec, _ kind: MetricKind) -> some View {
        HStack(spacing: 6) {
            Label(spec.title, systemImage: spec.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(kind == .leanMass ? Color.cyan : spec.tint).lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
    }
}

/// The Health-style dark card: coloured title, gray timestamp and chevron, then content.
struct SummaryCard<Content: View>: View {
    let title: String, symbol: String, tint: Color
    var trailing: String?
    var chevron = true
    @ViewBuilder var content: Content

    init(title: String, symbol: String, tint: Color, trailing: String?, chevron: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title; self.symbol = symbol; self.tint = tint; self.trailing = trailing; self.chevron = chevron; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label { Text(title) } icon: { Image(systemName: symbol).frame(width: 26) }.font(.headline).foregroundStyle(tint).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 8)
                if let trailing { Text(trailing).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            content
        }
        .foodCard()
    }
}

/// Only the calories route has a matching source view (the whole rings card); the ring-specific routes push normally.
private struct ZoomIfSource: ViewModifier {
    let route: SummaryRoute
    let zoom: Namespace.ID
    func body(content: Content) -> some View {
        if route == .calories || route == .weight || route == .energy || route == .activity || route == .bodyFat || route == .leanMass { content.navigationTransition(.zoom(sourceID: route, in: zoom)) }
        else { content }
    }
}

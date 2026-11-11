import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Where a Summary card goes. Every card pushes a detail page (tab bar hidden, like Apple Health); none jumps to a tab.
enum SummaryRoute: Hashable { case weight, calories, macros, energy, activity, bodyFat, leanMass
    #if DEBUG
    case expenditureDebug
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
    private var prefs = TrendPrefs()
    @AppStorage(SettingsKey.healthEnabled, store: SharedStore.defaults) private var healthOn = false
    @State private var activity: DayActivity?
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
    @State private var showAddChoices = false
    @State private var showAddBodyFat = false

    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var todays: [LogEntry] { allEntries.filter { $0.day == today } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    AggressiveBannerHost()
                    if activeGoals.isEmpty && !onboardingDone { setupCard }
                    sectionHeader("Today", trailing: ("Food", { router.tab = .food }))
                    #if DEBUG
                    if let v = UserDefaults.standard.string(forKey: "summaryRings"), let style = RingStyleMock(rawValue: v) {
                        RingCardMock(style: style, eaten: todays.totals, target: targets.current(on: today))      // mock for choosing a style
                    } else { classicTodayCards }
                    #else
                    classicTodayCards
                    #endif

                    sectionHeader("Trends")
                    weightCard
                    bodyCompositionTiles
                    energyCard.id("energy")
                    activityCard
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
            #if DEBUG
            .task { if DebugLaunch.scrollTo == "energy" { try? await Task.sleep(for: .seconds(1.5)); proxy.scrollTo("energy", anchor: .center) } }
            #endif
            }
            .contentMargins(.bottom, 80, for: .scrollContent)
            .background(Color.page)
            .navigationTitle("Summary")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add", systemImage: "plus") { showAddChoices = true }.tint(.primary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Profile and Settings", systemImage: "person.crop.circle") { showSettings = true }.tint(.primary)
                }
            }
            .navigationDestination(for: SummaryRoute.self) { route in
                Group { switch route {
                case .weight: WeightDetailScreen()
                case .calories: CaloriesDetailScreen()
                case .macros: NutritionDayScreen(day: today)
                case .energy: ExpenditureScreen()
                case .activity: ActivityDetailScreen(kind: .steps)
                case .bodyFat: MetricDetailScreen(kind: .bodyFat)
                case .leanMass: MetricDetailScreen(kind: .leanMass)
                #if DEBUG
                case .expenditureDebug: ExpenditureDebugView()
                #endif
                } }
                .navigationTransition(.zoom(sourceID: route, in: zoom))
            }
            .sheet(isPresented: $showSettings, onDismiss: { Task { await expenditure.refresh(context) } }) { SettingsView() }
            .confirmationDialog("Add", isPresented: $showAddChoices, titleVisibility: .hidden) {
                Button("Food") { router.presentAdd() }
                Button("Weight") { showAddWeight = true }
                Button("Body Fat") { showAddBodyFat = true }
            }
            .sheet(isPresented: $showGoalSetup, onDismiss: { Task { await expenditure.refresh(context) } }) { GoalSetupView() }
            .sheet(isPresented: $showAddWeight) { AddWeightSheet().presentationDetents([.medium]).presentationDragIndicator(.visible) }
            .sheet(isPresented: $showAddBodyFat) { MetricAddSheet(kind: .bodyFat).presentationDetents([.medium]).presentationDragIndicator(.visible) }
            .task(id: "\(allEntries.count)-\(weights.count)-\(metrics.count)-\(statuses.filter(\.isComplete).count)-\(scenePhase == .active)") {
                if scenePhase == .active { await expenditure.refresh(context) }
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
            Label("Set Up Your Plan", systemImage: "target").font(.headline).foregroundStyle(.green)
            Text("Three short steps give you a calorie target and a starting estimate. You can skip this and log food right away.").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button { showGoalSetup = true } label: { Text("Set Up").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).tint(.actionGreen)
                Button { onboardingDone = true } label: { Text("Not Now").frame(maxWidth: .infinity) }.buttonStyle(.bordered).tint(.primary)
            }
            .controlSize(.large)
        }
        .foodCard()
    }

    @ViewBuilder private var classicTodayCards: some View {
        NavigationLink(value: SummaryRoute.calories) { CaloriesCard(eaten: todays.totals, target: targets.current(on: today)) }.matchedTransitionSource(id: SummaryRoute.calories, in: zoom)
        NavigationLink(value: SummaryRoute.macros) { MacrosCard(eaten: todays.totals, target: targets.current(on: today)) }.matchedTransitionSource(id: SummaryRoute.macros, in: zoom)
    }

    private func sectionHeader(_ title: String, trailing: (String, () -> Void)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            if let (label, action) = trailing {
                Button(action: action) { HStack(spacing: 4) { Text(label); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)) } }.font(.subheadline).foregroundStyle(.tint).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)          // 16 + the page's 16 = the card text edge (it was 20, 4 pt in from the card text)
    }

    // MARK: trends

    @ViewBuilder private var weightCard: some View {
        let series = MetricSeries(entries: weights, config: prefs.config)
        if let latest = series.latest {
            let unit = prefs.unit
            NavigationLink(value: SummaryRoute.weight) {
                SummaryCard(title: "Trend Weight", symbol: "scalemass.fill", tint: .purple,
                            trailing: weights.last?.date.formatted(date: .omitted, time: .shortened)) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            BigValue(value: Fmt.weight(latest.trendKg, unit), unit: unit.rawValue, size: 38)
                            Text(rateText(series, unit)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Sparkline(points: Array(series.all.suffix(15))).frame(width: 110, height: 44)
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
                SummaryCard(title: "Energy Balance", symbol: "flame.fill", tint: .orange, trailing: r.state == .adaptive ? "\(r.confidence.level.title) confidence" : "Starting estimate") {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) { balanceOrDash(eaten, e); Spacer(minLength: 8); expenditureValue(e) }
                        VStack(alignment: .leading, spacing: 6) { balanceOrDash(eaten, e); expenditureValue(e) }
                    }
                    Text(eaten < 1 ? "Log food to see your balance" : "\(NumFmt.grouped(eaten)) eaten today").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }.matchedTransitionSource(id: SummaryRoute.energy, in: zoom)
        } else {
            Button { if expenditure.loaded { path.append(.energy) } } label: {
                SummaryCard(title: "Energy Balance", symbol: "flame.fill", tint: .orange, trailing: nil, chevron: expenditure.loaded) {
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
            Text(NumFmt.grouped(e)).font(.system(.title3, weight: .semibold)).foregroundStyle(.orange)
            Text("expenditure").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var activityCard: some View {
        if healthOn, let a = activity, !a.isEmpty {
            NavigationLink(value: SummaryRoute.activity) {
                SummaryCard(title: "Steps & Active Energy", symbol: "figure.walk", tint: .red, trailing: "Today") {
                    HStack(alignment: .firstTextBaseline, spacing: 24) {
                        BigValue(value: NumFmt.grouped(a.steps), unit: "steps", size: 30)
                        BigValue(value: NumFmt.grouped(a.activeKcal), unit: "kcal", size: 30)
                    }
                    .lineLimit(1)
                }
            }.matchedTransitionSource(id: SummaryRoute.activity, in: zoom)
        }
    }

    @ViewBuilder private var bodyCompositionTiles: some View {
        // always there, so body fat history is one tap from Summary (an empty tile opens a screen that explains and offers to add a reading)
        HStack(alignment: .top, spacing: 12) {
            NavigationLink(value: SummaryRoute.bodyFat) { bodyTile(.bodyFat) }.matchedTransitionSource(id: SummaryRoute.bodyFat, in: zoom)
            NavigationLink(value: SummaryRoute.leanMass) { bodyTile(.leanMass) }.matchedTransitionSource(id: SummaryRoute.leanMass, in: zoom)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func bodyTile(_ kind: MetricKind) -> AnyView {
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

// MARK: today cards

struct CaloriesCard: View {
    let eaten: Nutrition
    let target: DailyTarget?

    var body: some View {
        SummaryCard(title: "Calories", symbol: "fork.knife", tint: .green, trailing: nil) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    BigValue(value: NumFmt.grouped(eaten.kcal), unit: "kcal eaten", size: 34)
                    Spacer()
                    if let t = target {
                        let left = t.kcal - eaten.kcal
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(NumFmt.grouped(abs(left)))").font(.system(.title3, weight: .semibold)).foregroundStyle(left < 0 ? Color.red : Color.green).monospacedDigit().rolling(left)
                            Text(left < 0 ? "over" : "left").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let t = target {
                    ProgressView(value: min(1, eaten.kcal / max(t.kcal, 1))).tint(.green).animation(.smooth, value: eaten.kcal)
                    Text("Target \(NumFmt.grouped(t.kcal)) kcal").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Set up your plan to see what's left.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

}

struct MacrosCard: View {
    let eaten: Nutrition
    let target: DailyTarget?

    var body: some View {
        SummaryCard(title: "Protein, Carbs & Fat", symbol: "chart.pie.fill", tint: .blue, trailing: nil) {
            VStack(spacing: 12) {
                row("Protein", eaten.protein, target?.protein, .protein)
                row("Carbs", eaten.carbs, target?.carbs, .carbs)
                row("Fat", eaten.fat, target?.fat, .fat)
            }
        }
    }

    /// A name, "eaten / target g", and a plain progress bar in the macro's colour (native, no ring-chart imitation).
    private func row(_ name: String, _ v: Double, _ t: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.subheadline.weight(.semibold))
                Spacer()
                (Text(t.map { "\(NumFmt.int(v)) / \(NumFmt.int($0))" } ?? NumFmt.int(v)).font(.system(.body, weight: .semibold)).foregroundStyle(color).monospacedDigit()
                 + Text(" g").font(.caption).foregroundStyle(.secondary)).rolling(v)
            }
            ProgressView(value: min(1, max(0, (t ?? 0) > 0 ? v / (t ?? 1) : 0))).tint(color).animation(.smooth, value: v)
        }
        .accessibilityElement(children: .combine)
    }
}

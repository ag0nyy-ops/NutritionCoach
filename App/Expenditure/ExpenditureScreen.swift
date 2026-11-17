import SwiftUI
import SwiftData
import Charts
import NutritionCore
import NutritionModels

/// Phase 3: adaptive expenditure. The big number, the weekly chart, this window's math and how sure we are.
struct ExpenditureScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(sort: \LogEntry.timestamp) private var entries: [LogEntry]
    @Query private var statuses: [DayStatus]
    @AppStorage(SettingsKey.healthEnabled, store: SharedStore.defaults) private var healthOn = false
    @State private var range = 1          // M
    @State private var watch: DayActivity?
    @State private var showSettings = false
    private var model = ExpenditureModel.shared
    private let ranges = [("W", 2), ("M", 4), ("3M", 13), ("6M", 26), ("Y", 52), ("All", 1000)]     // weekly blocks; the same six segments as every other detail page

    private var snap: ExpenditureSnapshot { model.snapshot }
    private var unit: WeightUnit { snap.unit }
    private var refreshKey: String { "\(entries.count)-\(weights.count)-\(statuses.filter(\.isComplete).count)" }

    var body: some View {
        List {
            if let r = model.latest {
                headerSection(r)
                if r.state == .adaptive { mathSection(r) } else { seedSection(r) }
                confidenceSection(r)
                Section {
                    NavigationLink { ExpenditureRecordsView() } label: { LabeledContent("Show All Data", value: "\(snap.series.count)") }
                } footer: {
                    Text("Expenditure comes from what you ate and how your weigh-ins changed, not from watch estimates. Incomplete days are left out.")
                }
                #if DEBUG
                Section { NavigationLink { ExpenditureDebugView() } label: { Label("Debug Inputs", systemImage: "ladybug") } }
                #endif
            } else if model.loaded {
                needsProfileSection
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .navigationTitle("Expenditure").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showSettings, onDismiss: { Task { await model.refresh(context) } }) { SettingsView() }
        .task(id: refreshKey) { await model.refresh(context) }
        .task { if healthOn { watch = await HealthWeightStore().activity(on: Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now) } }
    }

    // MARK: header + chart

    @ViewBuilder private func headerSection(_ r: ExpenditureResult) -> some View {
        let weeks = ExpenditureWeeks.blocks(snap.series, count: ranges[range].1)
        if r.state == .adaptive {
            Section { Picker("Range", selection: $range) { ForEach(ranges.indices, id: \.self) { Text(ranges[$0].0).tag($0) } }.pickerStyle(.segmented) }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(r.state == .adaptive ? "ESTIMATED EXPENDITURE" : "STARTING ESTIMATE").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    BigValue(value: r.smoothed.map(ExpenditureText.kcal) ?? "—", unit: "kcal/day", size: 34)
                    Spacer(minLength: 4)
                    changePill
                }
            }
            if r.state == .adaptive, weeks.count >= 2 {
                ExpenditureChart(weeks: weeks)
                HStack(spacing: 14) {
                    Label("Expenditure", systemImage: "circle.fill").foregroundStyle(.orange, .secondary)
                    Label("Intake, weekly average", systemImage: "circle.dotted").foregroundStyle(Color(.systemGray), .secondary)
                }
                .font(.footnote).foregroundStyle(.secondary).labelStyle(LegendLabelStyle())
            } else {
                buildingPanel(r)
            }
        }
    }

    @ViewBuilder private var changePill: some View {
        if let c = snap.weeklyChange, model.latest?.state == .adaptive {
            Text(c.rounded() == 0 ? "steady" : "\(Fmt.signed(c, digits: 0)) /wk")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                .accessibilityLabel("Changed by \(Int(c.rounded())) kilocalories per day over the last week")
        }
    }

    /// Before there are 14 complete days (or a recent weigh-in), say exactly what's missing.
    private func buildingPanel(_ r: ExpenditureResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(r.state == .seeded ? "Using your starting estimate" : "Building your estimate").font(.headline)
            ProgressView(value: min(1, Double(r.completeDays) / 14)).tint(.orange)
            Text("\(r.completeDays) of 14 complete days so far").font(.subheadline).foregroundStyle(.secondary)
            ForEach(r.shortfalls.filter { !$0.contains("complete days needed") }, id: \.self) { Label($0, systemImage: "circle.dashed").font(.footnote).foregroundStyle(.secondary) }
        }
    }

    // MARK: math

    private func mathSection(_ r: ExpenditureResult) -> some View {
        let stored = r.storedKcalPerDay ?? 0
        return Section {
            LabeledContent("Average Intake", value: "\(ExpenditureText.kcal(r.avgIntake ?? 0)) kcal")
            LabeledContent("Weight Change") {
                Text("\(ExpenditureText.trendRate(r, unit) ?? "—") · \(NumFmt.grouped(abs(stored))) kcal/day \(stored < 0 ? "from stores" : "stored")")
            }
            LabeledContent("Energy per \(unit.rawValue)") { densityText(r) }
            LabeledContent("Raw Estimate", value: "\(ExpenditureText.kcal(r.raw ?? 0)) kcal")
            if r.blendWeight < 1, let s = r.seed {
                LabeledContent("Starting Estimate", value: "\(ExpenditureText.kcal(s)) kcal")
                LabeledContent("Weight on Your Data", value: "\(Int((r.blendWeight * 100).rounded()))%")
            }
            LabeledContent("Smoothed Estimate") { Text("\(ExpenditureText.kcal(r.smoothed ?? 0)) kcal").fontWeight(.semibold).foregroundStyle(.orange) }
        } header: { Text("This Week's Math") }
    }

    private func densityText(_ r: ExpenditureResult) -> Text {
        let perUnit = r.density * (unit == .lb ? WeightUnit.kgPerLb : 1)
        let v = ExpenditureText.kcal(perUnit)
        switch r.densitySource {
        case .flat: return Text("\(v) kcal · flat")
        case .composition(let share): return Text("\(v) kcal · \(Int((share * 100).rounded()))% fat")
        }
    }

    private func seedSection(_ r: ExpenditureResult) -> some View {
        let p = EnergyProfile.load()
        return Section("How It's Seeded") {
            if let s = r.seed, let p {
                LabeledContent("Resting Energy", value: "\(ExpenditureText.kcal(s / p.activity.multiplier)) kcal")
                LabeledContent("Activity", value: "× \(p.activity.multiplier.formatted(.number.precision(.fractionLength(2)))) · \(p.activity.title)")
                LabeledContent("Starting Estimate") { Text("\(ExpenditureText.kcal(s)) kcal").fontWeight(.semibold).foregroundStyle(.orange) }
            }
        }
    }

    // MARK: confidence

    private func confidenceSection(_ r: ExpenditureResult) -> some View {
        let c = r.confidence
        let span = max(r.spanDays, 1)
        return Section {
            LabeledContent("Confidence") { Text(c.level.title).fontWeight(.semibold).foregroundStyle(ExpenditureText.tint(c.level)) }
            LabeledContent("Complete Days", value: "\(r.completeDays) of \(span)")
            LabeledContent("Weigh-Ins", value: "\(r.weighIns) of \(span + 1)")        // a span of N days holds N + 1 days to weigh in on
            if r.state == .adaptive, let d = c.disagreement {
                Label { Text(ExpenditureText.disagreement(d, unit)).font(.footnote).foregroundStyle(.secondary) } icon: {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                }
            }
            if r.state == .adaptive {
                DisclosureGroup("Why") {
                    ForEach(c.factors, id: \.kind) { f in
                        Label { Text(ExpenditureText.why(f, span: span, unit: unit)).font(.footnote).foregroundStyle(.secondary) } icon: {
                            Image(systemName: "circle.fill").font(.caption2).foregroundStyle(ExpenditureText.tint(f.rating))
                        }
                    }
                }
            }
            NavigationLink { ActivityDetailScreen(kind: .energy) } label: { LabeledContent("Apple Watch Energy") { watchValue } }
        } header: { Text("Confidence") }
    }

    private var watchValue: Text {
        Text(watch.flatMap { $0.isEmpty ? nil : ExpenditureText.kcal($0.burned) }.map { "\($0) · not used" } ?? "not used")
    }

    // MARK: before there is an estimate

    private var needsProfileSection: some View {
        Section {
            ContentUnavailableView {
                Label("Not Enough Yet", systemImage: "flame")
            } description: {
                Text("Add your height, age and sex. After 14 complete days of logging and weigh-ins, this uses your own data.")
            } actions: {
                Button("Set Up Profile") { showSettings = true }.buttonStyle(.borderedProminent).tint(.actionGreen)
            }
            .listRowBackground(Color.clear)
        }
    }
}

/// Small coloured marker + text for chart legends.
private struct LegendLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.icon.imageScale(.small); configuration.title }
    }
}

// MARK: chart

private struct ExpenditureChart: View {
    let weeks: [ExpenditureWeek]

    private var bounds: (lo: Double, hi: Double) {
        let vals = weeks.flatMap { [$0.expenditure] + ($0.intake.map { [$0] } ?? []) }
        let lo = floor(((vals.min() ?? 2000) - 150) / 500) * 500, hi = ceil(((vals.max() ?? 3000) + 100) / 500) * 500
        return (lo, max(hi, lo + 1000))
    }

    var body: some View {
        let b = bounds
        let tick = max(500, ceil((b.hi - b.lo) / 3 / 500) * 500)        // even steps, so "2.0k, 2.5k, 3.0k" never reads as uneven
        let barWidth: CGFloat = weeks.count <= 6 ? 22 : (weeks.count <= 14 ? 16 : (weeks.count <= 28 ? 8 : 4))
        Chart {
            // intake is a line on the same kcal axis (bars would need a zero baseline, and a cut-off axis made them float and collide with the labels)
            ForEach(weeks.filter { $0.intake != nil }, id: \.endDay) { w in
                LineMark(x: .value("Week ending", w.endDay, unit: .day), y: .value("Intake", w.intake ?? 0), series: .value("Series", "Intake"))
                    .foregroundStyle(Color(.systemGray)).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4])).interpolationMethod(.monotone)
                PointMark(x: .value("Week ending", w.endDay, unit: .day), y: .value("Intake", w.intake ?? 0)).foregroundStyle(Color(.systemGray)).symbolSize(weeks.count > 14 ? 10 : 26)
            }
            ForEach(weeks, id: \.endDay) { w in
                LineMark(x: .value("Week ending", w.endDay, unit: .day), y: .value("Expenditure", w.expenditure), series: .value("Series", "Expenditure"))
                    .foregroundStyle(.orange).lineStyle(StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)).interpolationMethod(.monotone)
                PointMark(x: .value("Week ending", w.endDay, unit: .day), y: .value("Expenditure", w.expenditure)).foregroundStyle(.orange).symbolSize(weeks.count > 14 ? 14 : 42)
            }
        }
        .chartYScale(domain: b.lo...b.hi)
        .chartYAxis {
            AxisMarks(position: .trailing, values: Array(stride(from: b.lo + tick, through: b.hi, by: tick))) { v in
                AxisGridLine().foregroundStyle(Color(.separator))
                AxisValueLabel { if let d = v.as(Double.self) { Text(ExpenditureText.axis(d)) } }
            }
        }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
        .chartXScale(range: .plotDimension(padding: 12))
        .frame(height: 206)
        .accessibilityLabel("Weekly expenditure from \(ExpenditureText.kcal(weeks.first?.expenditure ?? 0)) to \(ExpenditureText.kcal(weeks.last?.expenditure ?? 0)) kilocalories")
    }
}

/// Every day's smoothed estimate, newest first.
struct ExpenditureRecordsView: View {
    private var model = ExpenditureModel.shared
    var body: some View {
        List(model.snapshot.series.reversed(), id: \.day) { r in
            LabeledContent(r.day.formatted(.dateTime.weekday(.abbreviated).month().day().year())) {
                Text("\(NumFmt.grouped(r.smoothed ?? 0)) kcal").monospacedDigit()
            }
        }
        .navigationTitle("All Expenditure Data").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .overlay { if model.snapshot.series.isEmpty { ContentUnavailableView("No data yet", systemImage: "flame") } }
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// One reading in the "show all data" list, whatever metric it belongs to.
struct MetricRecord: Identifiable {
    let id: UUID
    let date: Date
    let stored: Double
    let source: String
    let delete: () -> Void
}

/// Health-style "Show All Data": date, value, source app; swipe to delete; + to add one by hand.
struct MetricRecordsList: View {
    let spec: MetricSpec
    let unit: WeightUnit
    let records: [MetricRecord]
    let addSheet: AnyView

    @State private var showAdd = false

    var body: some View {
        List {
            if records.isEmpty {
                ContentUnavailableView("No data", systemImage: spec.symbol, description: Text("Add a reading, or connect Apple Health in Settings."))
                    .listRowBackground(Color.clear)
            }
            ForEach(records) { r in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(spec.format(r.stored, unit)) \(spec.unitLabel(unit))")
                            .font(.system(.body, weight: .semibold)).monospacedDigit()
                        Text(r.source).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
                .swipeActions { Button("Delete", role: .destructive, action: r.delete) }
            }
        }
        .navigationTitle("All \(spec.title) Data")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add \(spec.title)", systemImage: "plus") { showAdd = true }.tint(.primary) } }
        .sheet(isPresented: $showAdd) { addSheet }
    }
}

/// Source label for the list: the scale app's name for Health samples, "Manual" for typed ones.
func sourceLabel(source: String, sourceName: String) -> String {
    if !sourceName.isEmpty { return sourceName }
    return source == "healthkit" ? "Apple Health" : "Manual"
}

struct WeightRecordsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date, order: .reverse) private var entries: [WeightEntry]
    private var prefs = TrendPrefs()
    var body: some View {
        MetricRecordsList(spec: MetricSpec(kind: .weight), unit: prefs.unit,
                          records: entries.map { e in
                              MetricRecord(id: e.id, date: e.date, stored: e.kg, source: sourceLabel(source: e.source, sourceName: e.sourceName)) {
                                  DataActions.delete(e, context: context)
                              }
                          },
                          addSheet: AnyView(AddWeightSheet()))
    }
}

struct BodyMetricRecordsView: View {
    let kind: MetricKind
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMetricEntry.date, order: .reverse) private var all: [BodyMetricEntry]
    private var prefs = TrendPrefs()
    init(kind: MetricKind) { self.kind = kind }

    var body: some View {
        let metric: BodyMetric = kind == .bodyFat ? .bodyFat : .leanMass
        MetricRecordsList(spec: MetricSpec(kind: kind), unit: prefs.unit,
                          records: all.filter { $0.kind == metric }.map { e in
                              MetricRecord(id: e.id, date: e.date, stored: e.value, source: sourceLabel(source: e.healthKitUUID == nil ? "manual" : "healthkit", sourceName: e.sourceName)) {
                                  context.delete(e); try? context.save()
                              }
                          },
                          addSheet: AnyView(MetricAddSheet(kind: kind)))
    }
}

/// Manual body-fat / lean-mass reading (kept on this device; Health isn't written for these).
struct MetricAddSheet: View {
    let kind: MetricKind
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    private var prefs = TrendPrefs()
    @State private var text = ""
    @State private var date = Date()
    @State private var saved = false
    @FocusState private var focused: Bool

    init(kind: MetricKind) { self.kind = kind }
    private var spec: MetricSpec { MetricSpec(kind: kind) }
    private var stored: Double? {
        guard let v = Double(text.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let s = spec.stored(fromDisplay: v, prefs.unit)
        return spec.validRange.contains(s) ? s : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField(spec.title, text: $text).keyboardType(.decimalPad).focused($focused)
                            .font(.system(.largeTitle, weight: .semibold))
                        Text(spec.unitLabel(prefs.unit)).foregroundStyle(.secondary)
                    }
                    DatePicker("Date", selection: $date, in: ...Date.now)
                }
            }
            .keyboardDone()
            .navigationTitle("Add \(spec.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark") { save() }.disabled(stored == nil) }
            }
            .sensoryFeedback(.success, trigger: saved)
            .onAppear { focused = true }
        }
        .presentationDetents([.medium]).presentationDragIndicator(.visible)
    }

    private func save() {
        guard let stored else { return }
        context.insert(BodyMetricEntry(kind: kind == .bodyFat ? .bodyFat : .leanMass, date: date, value: stored, sourceName: "Manual"))
        try? context.save()
        saved.toggle()
        dismiss()
    }
}

/// Full detail screen for body fat or lean mass: same chart, toggles, changes card and data list as weight.
struct MetricDetailScreen: View {
    let kind: MetricKind
    @Query(sort: \BodyMetricEntry.date) private var all: [BodyMetricEntry]
    private var prefs = TrendPrefs()
    @State private var showAdd = false
    @State private var range = WeightRange.month
    init(kind: MetricKind) { self.kind = kind }

    var body: some View {
        let spec = MetricSpec(kind: kind)
        let metric: BodyMetric = kind == .bodyFat ? .bodyFat : .leanMass
        let rows = all.filter { $0.kind == metric }
        let series = MetricSeries(values: rows.map { ($0.date, $0.value) }, config: spec.trendConfig(prefs.config), through: .now)   // same window as weight: ends today
        List {
            if rows.isEmpty {
                ContentUnavailableView("No \(spec.title.lowercased()) data", systemImage: spec.symbol,
                                       description: Text("Add a reading, or let your scale write it to Apple Health."))
                    .listRowBackground(Color.clear)
            } else {
                Section { MetricChartCard(spec: spec, series: series, unit: prefs.unit, range: $range) }
                Section {
                    NavigationLink { BodyMetricRecordsView(kind: kind) } label: {
                        LabeledContent("Show All Data", value: "\(rows.count)")
                    }
                }
                Section("Change") { MetricChangesCard(spec: spec, points: series.all, unit: prefs.unit, range: range) }
            }
        }
        .navigationTitle(spec.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        #if DEBUG
        .onAppear { if let r = DebugLaunch.range { range = r } }
        #endif
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add \(spec.title)", systemImage: "plus") { showAdd = true }.tint(.primary) } }
        .sheet(isPresented: $showAdd) { MetricAddSheet(kind: kind).presentationDetents([.medium]).presentationDragIndicator(.visible) }
    }
}

/// Progress-tab card for body fat / lean mass: latest trend value and a small sparkline; tap for the detail screen.
struct BodyMetricCard: View {
    let kind: MetricKind
    let rows: [BodyMetricEntry]
    let unit: WeightUnit
    let config: TrendConfig

    var body: some View {
        let spec = MetricSpec(kind: kind)
        let series = MetricSeries(values: rows.map { ($0.date, $0.value) }, config: spec.trendConfig(config))
        if let last = series.latest {
            NavigationLink { MetricDetailScreen(kind: kind) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(spec.title, systemImage: spec.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(spec.tint)
                        Spacer()
                        Text(rows.last?.date.formatted(date: .abbreviated, time: .omitted) ?? "").font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack(alignment: .bottom) {
                        BigValue(value: spec.format(last.trendKg, unit), unit: spec.unitLabel(unit))
                        Spacer(minLength: 8)
                        Sparkline(points: Array(series.all.suffix(60)), tint: spec.tint).frame(width: 100, height: 40)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

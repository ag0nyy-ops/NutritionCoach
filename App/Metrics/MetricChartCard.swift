import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// Range picker + header + chart + legend. Used by weight, body fat and lean mass.
struct MetricChartCard: View {
    let spec: MetricSpec
    let series: MetricSeries
    let unit: WeightUnit
    var goal: (kind: GoalKind, kg: Double)?

    @AppStorage(SettingsKey.showRaw, store: SharedStore.defaults) private var showRawPref = true
    @AppStorage(SettingsKey.show7Day, store: SharedStore.defaults) private var show7Pref = false
    @AppStorage(SettingsKey.showWeekly, store: SharedStore.defaults) private var showWeeklyPref = false
    @Binding var range: WeightRange
    @State private var selectedDay: Date?

    init(spec: MetricSpec, series: MetricSeries, unit: WeightUnit, goal: (kind: GoalKind, kg: Double)? = nil, range: Binding<WeightRange>) {
        self.spec = spec; self.series = series; self.unit = unit; self.goal = goal; _range = range
    }

    // Toggles that can't mean anything with this little data are hidden and treated as off.
    private var can7: Bool { series.canShow7Day }
    private var canWeekly: Bool { series.canShowWeekly }
    private var showRaw: Bool { showRawPref }
    private var show7: Bool { show7Pref && can7 }
    private var showWeekly: Bool { showWeeklyPref && canWeekly }

    var body: some View {
        let pts = series.slice(range)
        let sel = selectedDay.flatMap { d in pts.min { abs($0.day.timeIntervalSince(d)) < abs($1.day.timeIntervalSince(d)) } }
        // Every child is width-constrained to the card, so the inner padding is identical in every toggle state.
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("Range", selection: $range) {
                    ForEach(WeightRange.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).sensoryFeedback(.selection, trigger: range)
                Menu {
                    Toggle("Raw readings", isOn: $showRawPref)
                    if can7 { Toggle("7-day average", isOn: $show7Pref) }
                    if canWeekly { Toggle("Weekly averages", isOn: $showWeeklyPref) }
                } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Chart options")
            }

            // Both headers are laid out so the card doesn't change height when you start inspecting a day.
            ZStack(alignment: .topLeading) {
                summaryHeader(pts).opacity(sel == nil ? 1 : 0).accessibilityHidden(sel != nil)
                inspectHeader(sel).opacity(sel == nil ? 0 : 1).accessibilityHidden(sel == nil)
            }

            MetricChart(spec: spec, pts: pts, unit: unit, goal: goal, rateKg: series.rateKg, range: range,
                        showRaw: showRaw, show7Day: show7, showWeekly: showWeekly, selectedDay: $selectedDay)
                .frame(height: 210)

            legend(hasStale: pts.reversed().prefix { $0.isCarried }.count >= 3)

            if let goal, let caption = projectionCaption(goal) {
                Text(caption).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        #if DEBUG
        .task {   // the chart clears a preset selection on first layout, so apply it a moment later
            guard let d = DebugLaunch.selectDaysAgo else { return }
            try? await Task.sleep(for: .seconds(1.5))
            selectedDay = Calendar.current.date(byAdding: .day, value: -d, to: .now)
        }
        #endif
    }

    // MARK: headers

    private func summaryHeader(_ pts: [TrendPoint]) -> some View {
        let value = VStack(alignment: .leading, spacing: 2) {
            Text(spec.title.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            if let last = series.latest { BigValue(value: spec.format(last.trendKg, unit), unit: spec.unitLabel(unit)) }
            if let f = pts.first?.day, let l = pts.last?.day {
                Text("\(f.formatted(.dateTime.month().day())) – \(l.formatted(.dateTime.month().day()))")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        let side = VStack(alignment: .trailing, spacing: 3) {
            if spec.hasGoalAndRate {
                if let r = series.rateKg {
                    chip(Fmt.rate(r, unit))
                    Text("14-day rate").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let p = series.ratePercent {
                        Text("\(Fmt.signed(p, digits: 2))% / wk").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } else if let f = pts.first, let l = pts.last, pts.count > 1 {
                chip(spec.formatDelta(l.trendKg - f.trendKg, unit))
                Text("over \(range.long)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top) { value; Spacer(minLength: 8); side }
            VStack(alignment: .leading, spacing: 8) { value; side.frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(spec.tint).lineLimit(1)
            .padding(.horizontal, 10).frame(minHeight: 28)
            .background(spec.tint.opacity(0.14), in: Capsule())
    }

    @ViewBuilder private func inspectHeader(_ sel: TrendPoint?) -> some View {
        if let sel {
            VStack(alignment: .leading, spacing: 6) {
                Text(sel.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                HStack(alignment: .top, spacing: 8) {
                    stat(spec.rawLabel, sel.scaleKg.map { spec.format($0, unit) } ?? "—", tint: spec.tint.opacity(0.6))
                    stat("TREND", spec.format(sel.trendKg, unit), tint: spec.tint)
                    stat("DIFF", sel.scaleKg.map { Fmt.signed(spec.display($0 - sel.trendKg, unit)) } ?? "—", tint: .secondary)
                }
                if sel.isCarried {
                    Text("No reading yet. Trend held from the last one.").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
            Text(value).font(Theme.Typography.metric).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: legend + caption

    /// One line when it fits (smaller type, nothing orphaned on a second line); wraps only as a fallback at large text sizes.
    /// "No new data" is only listed once the carried-forward tail is a few days long.
    private func legend(hasStale: Bool) -> some View {
        let items = Group {
            if showRaw { item("Reading") { Circle().fill(spec.tint.opacity(0.35)).frame(width: 8, height: 8) } }
            item("Trend") { Capsule().fill(spec.tint).frame(width: 14, height: 3) }
            if hasStale { item("No new data") { Capsule().fill(spec.tint.opacity(0.55)).frame(width: 14, height: 3).mask { HStack(spacing: 2) { ForEach(0..<3) { _ in Rectangle() } } } } }
            if show7 { item("7-day") { Capsule().fill(Color.indigo).frame(width: 14, height: 2) } }
            if showWeekly { item("Weekly") { Capsule().fill(Color.indigo).frame(width: 10, height: 5) } }
            if goal != nil { item("Goal") { Rectangle().stroke(spec.tint, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 14, height: 1.5) } }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { items }.font(.caption2)
            FlowLayout(spacing: 12, lineSpacing: 4) { items }.font(.caption)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func item<Icon: View>(_ title: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 4) { icon(); Text(title).lineLimit(1) }
    }

    /// "Goal 175 lb · projected late Jan 2027 (11 wk)": plain, one line, truncates rather than wraps.
    private func projectionCaption(_ goal: (kind: GoalKind, kg: Double)) -> String? {
        guard goal.kind != .maintain, let last = series.latest else { return nil }
        let g = "Goal \(unit.fromKg(goal.kg).formatted(.number.precision(.fractionLength(0...1)).grouping(.never))) \(unit.rawValue)"
        let p = TrendInsights.project(trendKg: last.trendKg, goalKg: goal.kg, kind: goal.kind,
                                      rateKgPerWeek: series.rateKg ?? 0, today: .now)
        switch p {
        case .onTrack(let date, let days)?:
            return "\(g) · projected \(FuzzyDate.phrase(date, relativeTo: .now)) (\(max(1, Int((Double(days) / 7).rounded()))) wk)"
        case .reached?: return "\(g) · reached"
        case .wrongDirection?: return "\(g) · trending away from it"
        case .stalled?, .tooFar?: return "\(g) · no projection at the current rate"
        case nil: return nil
        }
    }
}

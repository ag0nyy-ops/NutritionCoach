import SwiftUI
import Charts
import NutritionCore

/// The one chart behind weight, body fat and lean mass: trend + uncertainty band (dashed and faded where there's
/// no new data), raw dots, optional 7-day average and weekly-average ticks, and for weight a goal line (or a pinned
/// edge marker when the goal is off-scale) with a dashed projection. Drag or tap to inspect a day.
struct MetricChart: View {
    let spec: MetricSpec
    let pts: [TrendPoint]
    let unit: WeightUnit
    let goal: (kind: GoalKind, kg: Double)?
    let rateKg: Double?
    let range: WeightRange
    let showRaw: Bool, show7Day: Bool, showWeekly: Bool
    @Binding var selectedDay: Date?

    private let cal = Calendar.current
    private func u(_ v: Double) -> Double { spec.display(v, unit) }
    private var tint: Color { spec.tint }

    enum GoalPlacement { case none, line, above, below }

    struct Layout {
        var avg7: [(day: Date, value: Double)] = []
        var weekly: [(start: Date, end: Date, value: Double)] = []
        var projEnd: (day: Date, value: Double)?
        var reachesGoal = false
        var goal = GoalPlacement.none
        var y: ClosedRange<Double> = 0...1
        var x: ClosedRange<Date> = Date.now...Date.now.addingTimeInterval(86400)
    }

    /// All the geometry decisions in one place. The y-axis fits the data and its band (plus padding);
    /// it is NOT stretched to a far-away goal, and the projection is clipped to what's visible.
    private var layout: Layout {
        var l = Layout()
        guard let first = pts.first, let last = pts.last else { return l }
        let spanDays = max(pts.count - 1, 7)

        if show7Day { l.avg7 = Averages.rolling(pts).map { ($0.day, u($0.value)) } }
        if showWeekly {
            l.weekly = Averages.weekly(pts, calendar: cal).compactMap { w in
                let s = max(cal.date(byAdding: .hour, value: 12, to: w.weekStart)!, first.day)
                let e = min(cal.date(byAdding: .hour, value: 6 * 24 + 12, to: w.weekStart)!, last.day)
                return e > s ? (s, e, u(w.value)) : nil
            }
        }

        var vals: [Double] = []
        for p in pts {
            vals.append(u(p.trendKg - p.band)); vals.append(u(p.trendKg + p.band))
            if showRaw, let s = p.scaleKg { vals.append(u(s)) }
        }
        vals += l.avg7.map(\.value) + l.weekly.map(\.value)
        var lo = vals.min() ?? 0, hi = vals.max() ?? 1

        // Goal: draw the line only if it's within a quarter of the data's span of the data; otherwise pin an edge marker.
        if let goal {
            let g = u(goal.kg), slack = (hi - lo) * 0.25
            if g >= lo - slack && g <= hi + slack { lo = min(lo, g); hi = max(hi, g); l.goal = .line }
            else { l.goal = g > hi ? .above : .below }
        }
        let pad = max((hi - lo) * 0.08, spec.minPad(unit))
        // Leave room for the goal label on the side away from the data (below for a cut, above for a gain).
        var padLo = pad, padHi = pad
        if let goal, l.goal == .line {
            let g = u(goal.kg), room = max((hi - lo) * 0.17, unit == .lb ? 0.9 : 0.45)
            if goal.kind == .gain, g >= hi { padHi = room } else if goal.kind != .gain, g <= lo { padLo = room }
        }
        l.y = (lo - padLo)...(hi + padHi)

        // Dashed projection toward the goal, limited to ~35% past the visible span and clipped to the y-axis.
        var ext = 0
        if let goal, let rate = rateKg,
           case .onTrack(_, let days)? = TrendInsights.project(trendKg: last.trendKg, goalKg: goal.kg, kind: goal.kind,
                                                               rateKgPerWeek: rate, today: last.day, calendar: cal) {
            let perDay = u(rate) / 7, from = u(last.trendKg)
            let inAxis = perDay == 0 ? 0 : Int(((perDay < 0 ? l.y.lowerBound : l.y.upperBound) - from) / perDay)
            ext = min(days, Int((Double(spanDays) * 0.35).rounded(.up)), inAxis)
            if ext >= 2 {
                l.reachesGoal = l.goal == .line && days <= ext
                l.projEnd = (cal.date(byAdding: .day, value: ext, to: last.day)!,
                             l.reachesGoal ? u(goal.kg) : from + perDay * Double(ext))
            } else { ext = 0 }
        }
        l.x = first.day...cal.date(byAdding: .day, value: ext + 2, to: last.day)!
        return l
    }

    private var xFormat: Date.FormatStyle {
        range == .year || range == .all ? .dateTime.month(.abbreviated).year(.twoDigits) : .dateTime.month(.abbreviated).day()
    }

    var body: some View {
        let l = layout
        let sel = selectedDay.flatMap { d in pts.min { abs($0.day.timeIntervalSince(d)) < abs($1.day.timeIntervalSince(d)) } }
        let observed = pts.filter { !$0.isCarried }
        let tail = carriedTail
        Chart {
            band(observed, faded: false)
            if !tail.isEmpty { band(tail, faded: true) }
            if showRaw { rawDots }
            if show7Day { average(l) }
            if showWeekly { weeklyTicks(l) }
            trendLine(observed, series: "trend", dashed: false)
            if !tail.isEmpty { trendLine(tail, series: "carried", dashed: true) }
            projection(l)
            if l.goal == .line, let goal { goalLine(goal) }
            if let marker = sel ?? observed.last { selection(marker, isSelected: sel != nil) }
        }
        .chartYScale(domain: l.y)
        .chartXScale(domain: l.x)
        .chartYAxis { AxisMarks(position: .trailing) }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: xFormat) } }
        .chartXSelection(value: $selectedDay)
        .chartOverlay { proxy in overlay(l, proxy) }
        .sensoryFeedback(.selection, trigger: sel?.day)
    }

    /// Last real point + everything after it: no new weigh-ins, so the trend is held (drawn dashed and faded).
    private var carriedTail: [TrendPoint] {
        guard let i = pts.lastIndex(where: { !$0.isCarried }), i < pts.count - 1 else { return [] }
        return Array(pts[i...])
    }

    // MARK: marks

    /// ~95% band for the trend, soft-ending over the last few days so it doesn't stop at a hard vertical edge.
    @ChartContentBuilder private func band(_ points: [TrendPoint], faded: Bool) -> some ChartContent {
        let n = points.count
        ForEach(Array(points.enumerated()), id: \.element.day) { i, p in
            let fromEnd = n - 1 - i
            let k = fromEnd >= 3 ? 1.0 : 0.4 + 0.2 * Double(fromEnd)
            AreaMark(x: .value("Day", p.day, unit: .day),
                     yStart: .value("Low", u(p.trendKg - p.band * k)), yEnd: .value("High", u(p.trendKg + p.band * k)),
                     series: .value("Series", faded ? "bandCarried" : "band"))
                .foregroundStyle(tint.opacity(faded ? 0.07 : 0.14)).interpolationMethod(.monotone)
        }
    }

    @ChartContentBuilder private var rawDots: some ChartContent {
        let size: CGFloat = pts.count > 120 ? 8 : 26
        ForEach(pts, id: \.day) { p in
            if let s = p.scaleKg {
                PointMark(x: .value("Day", p.day, unit: .day), y: .value("Reading", u(s)))
                    .foregroundStyle(tint.opacity(0.35)).symbolSize(size)
            }
        }
    }

    @ChartContentBuilder private func average(_ l: Layout) -> some ChartContent {
        ForEach(l.avg7, id: \.day) { a in
            LineMark(x: .value("Day", a.day, unit: .day), y: .value("7-day average", a.value), series: .value("Series", "avg7"))
                .foregroundStyle(Color.indigo).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }

    /// One short horizontal tick per week at that week's average.
    @ChartContentBuilder private func weeklyTicks(_ l: Layout) -> some ChartContent {
        ForEach(l.weekly, id: \.start) { w in
            RuleMark(xStart: .value("Week", w.start), xEnd: .value("Week end", w.end), y: .value("Weekly average", w.value))
                .foregroundStyle(Color.indigo).lineStyle(StrokeStyle(lineWidth: 5, lineCap: .round))
        }
    }

    @ChartContentBuilder private func trendLine(_ points: [TrendPoint], series: String, dashed: Bool) -> some ChartContent {
        ForEach(points, id: \.day) { p in
            LineMark(x: .value("Day", p.day, unit: .day), y: .value("Trend", u(p.trendKg)), series: .value("Series", series))
                .foregroundStyle(tint.opacity(dashed ? 0.55 : 1))
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: dashed ? [2, 5] : []))
        }
    }

    @ChartContentBuilder private func projection(_ l: Layout) -> some ChartContent {
        if let last = pts.last, let e = l.projEnd {
            LineMark(x: .value("Day", last.day, unit: .day), y: .value("Projection", u(last.trendKg)), series: .value("Series", "proj"))
                .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5]))
            LineMark(x: .value("Day", e.day, unit: .day), y: .value("Projection", e.value), series: .value("Series", "proj"))
                .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 5]))
            if l.reachesGoal {
                // One label for goal + date, on the side away from the incoming line.
                PointMark(x: .value("Day", e.day, unit: .day), y: .value("Goal", e.value))
                    .foregroundStyle(tint).symbolSize(40)
                    .annotation(position: goal?.kind == .gain ? .top : .bottom, alignment: .trailing, spacing: 3,
                                overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                        Text("Goal · \(e.day.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(.caption2.weight(.semibold)).foregroundStyle(tint)
                    }
            }
        }
    }

    /// The dashed goal line itself. Its "Goal" label is placed by `overlay`, which can see where everything else is.
    @ChartContentBuilder private func goalLine(_ goal: (kind: GoalKind, kg: Double)) -> some ChartContent {
        RuleMark(y: .value("Goal", u(goal.kg)))
            .foregroundStyle(tint.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
    }

    @ChartContentBuilder private func selection(_ p: TrendPoint, isSelected: Bool) -> some ChartContent {
        if isSelected {
            RuleMark(x: .value("Day", p.day, unit: .day)).foregroundStyle(.secondary.opacity(0.4))
            if let s = p.scaleKg {
                PointMark(x: .value("Day", p.day, unit: .day), y: .value("Reading", u(s)))
                    .foregroundStyle(tint.opacity(0.6)).symbolSize(70)
            }
        }
        PointMark(x: .value("Day", p.day, unit: .day), y: .value("Trend", u(p.trendKg)))
            .foregroundStyle(p.isCarried ? tint.opacity(0.6) : tint).symbolSize(isSelected ? 90 : 110)
    }

    // MARK: overlay (goal label + off-scale marker)

    @ViewBuilder private func overlay(_ l: Layout, _ proxy: ChartProxy) -> some View {
        if let goal, let anchor = proxy.plotFrame {
            GeometryReader { geo in
                let f = geo[anchor]
                if l.goal == .above || l.goal == .below {
                    // Goal is off the visible scale: pin a marker inside the top/bottom edge instead of stretching the axis.
                    let value = unit.fromKg(goal.kg).formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
                    Text("Goal \(value) \(unit.rawValue) \(l.goal == .above ? "↑" : "↓")")
                        .font(.caption2.weight(.semibold)).foregroundStyle(tint)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.thinMaterial, in: Capsule())
                        .padding(4)
                        .frame(width: f.width, height: f.height, alignment: l.goal == .above ? .topLeading : .bottomLeading)       // the trend runs corner to corner, so this is the empty corner (trailing is where the projection leaves the plot)
                        .offset(x: f.minX, y: f.minY)
                } else if l.goal == .line, !l.reachesGoal, let rect = goalLabelRect(l, proxy, f, goal) {
                    Text("Goal").font(.caption2.weight(.semibold)).foregroundStyle(tint)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }

    /// Where the "Goal" label goes: at the trailing end of the line, but never on the trend line, its end dot, the
    /// band, a raw dot or the projection. Tries the other side of the line, then slides left.
    private func goalLabelRect(_ l: Layout, _ proxy: ChartProxy, _ f: CGRect, _ goal: (kind: GoalKind, kg: Double)) -> CGRect? {
        guard let gy = proxy.position(forY: u(goal.kg)) else { return nil }
        func pos(_ d: Date, _ v: Double) -> CGPoint? {
            proxy.position(for: (x: d.addingTimeInterval(43_200), y: v)).map { CGPoint(x: f.minX + $0.x, y: f.minY + $0.y) }
        }
        let visible = Array(pts.suffix(60))
        var step: CGFloat = 8
        if visible.count > 1, let a = pos(visible[0].day, 0), let b = pos(visible[1].day, 0) { step = max(8, abs(b.x - a.x) + 1) }

        var obstacles: [CGRect] = []
        for p in visible {
            guard let t = pos(p.day, u(p.trendKg)), let top = pos(p.day, u(p.trendKg + p.band)), let bot = pos(p.day, u(p.trendKg - p.band)) else { continue }
            obstacles.append(CGRect(x: t.x - step / 2, y: min(top.y, bot.y) - 2, width: step, height: abs(top.y - bot.y) + 4))   // band + line
            obstacles.append(CGRect(x: t.x - 7, y: t.y - 7, width: 14, height: 14))                                              // dot
            if showRaw, let s = p.scaleKg, let rp = pos(p.day, u(s)) { obstacles.append(CGRect(x: rp.x - 5, y: rp.y - 5, width: 10, height: 10)) }
        }
        if let last = pts.last, let e = l.projEnd, let a = pos(last.day, u(last.trendKg)), let b = pos(e.day, e.value) {
            for i in 0...10 {
                let t = CGFloat(i) / 10
                obstacles.append(CGRect(x: a.x + (b.x - a.x) * t - 5, y: a.y + (b.y - a.y) * t - 5, width: 10, height: 10))
            }
        }
        // the data normally lies on one side of the goal; prefer the other side
        let dataAbove = (pts.last.map { u($0.trendKg) } ?? 0) > u(goal.kg)
        let localPlot = CGRect(x: f.minX, y: f.minY, width: f.width, height: f.height)
        return LabelPlacement.place(size: CGSize(width: 34, height: 15), lineY: f.minY + gy, plot: localPlot,
                                    obstacles: obstacles, preferAbove: !dataAbove)
    }
}

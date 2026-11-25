import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

// MARK: what the feed is made of

/// One row of the feed. Meals and long gaps are markers on the rail between entries, never containers.
enum TimelineItem: Identifiable {
    /// A soft meal label where the meal changes, with that stretch's calories.
    case meal(Meal, kcal: Double, key: String)
    /// A quiet stretch of the day (2.5 h or more between two entries).
    case gap(minutes: Int, key: String)
    /// `showTime` is false for a food logged within 10 minutes of the one before it: they read as one moment.
    case entry(LogEntry, showTime: Bool)
    case empty(today: Bool)
    case now
    case composer
    case footer

    static let composerID = "composer"

    var id: String {
        switch self {
        case .meal(_, _, let key), .gap(_, let key): key
        case .entry(let e, _): e.id.uuidString
        case .empty: "empty"
        case .now: "now"
        case .composer: Self.composerID
        case .footer: "footer"
        }
    }

    /// Builds the feed for one day: entries by time, a meal label where the meal changes, a gap marker for long quiet stretches,
    /// then "now" (today only), the composer and the day footer.
    static func feed(_ entries: [LogEntry], isToday: Bool) -> [TimelineItem] {
        let order = Dictionary(uniqueKeysWithValues: Meal.allCases.enumerated().map { ($0.element, $0.offset) })
        let sorted = entries.sorted { a, b in
            a.timestamp != b.timestamp ? a.timestamp < b.timestamp : (order[a.meal] ?? 0) < (order[b.meal] ?? 0)
        }
        // consecutive runs of one meal, so each label can carry its own calories
        var runs: [[LogEntry]] = []
        for e in sorted {
            if let last = runs.last?.last, last.meal == e.meal { runs[runs.count - 1].append(e) } else { runs.append([e]) }
        }
        var out: [TimelineItem] = []
        var previous: LogEntry?
        for run in runs {
            for (i, e) in run.enumerated() {
                let minutes = previous.map { e.timestamp.timeIntervalSince($0.timestamp) / 60 } ?? 0
                if minutes >= 150 { out.append(.gap(minutes: Int(minutes), key: "gap-\(e.id.uuidString)")) }
                if i == 0 { out.append(.meal(e.meal, kcal: run.totals.kcal, key: "meal-\(e.id.uuidString)")) }
                out.append(.entry(e, showTime: previous == nil || i == 0 || minutes >= 10))
                previous = e
            }
        }
        if sorted.isEmpty { out.append(.empty(today: isToday)) }
        if isToday { out.append(.now) }
        out.append(.composer)
        out.append(.footer)
        return out
    }
}

enum TimelineFormat {
    static func gap(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}

// MARK: the rail

/// The vertical line down the left of the feed, with the node for its row. Drawn behind each row at the row's full height, so the line runs
/// unbroken from the first entry to the composer.
struct TimelineRail: View {
    enum Node: Equatable { case entry, imported, none, now, add, open }
    let node: Node
    /// No line above the node (the first row) or below it (the composer, the end of the feed).
    var startsHere = false
    var endsHere = false
    var dashed = false

    static let width: CGFloat = 18
    /// Where the node sits from the top of the row: level with the row's first line of text.
    static let nodeY: CGFloat = 18

    private var nodeSize: CGFloat {
        switch node { case .entry, .imported, .open: 9; case .now: 11; case .add: 18; case .none: 0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            line.frame(height: max(0, Self.nodeY - nodeSize / 2)).opacity(startsHere ? 0 : 1)
            nodeView.frame(width: max(nodeSize, 1), height: nodeSize)
            line.frame(maxHeight: .infinity).opacity(endsHere ? 0 : 1)
        }
        .frame(width: Self.width)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var line: some View {
        if dashed {
            TimelineVerticalLine()
                .stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
                .frame(width: 1.5)
        } else {
            Rectangle().fill(Theme.Surface.separator).frame(width: 1.5)
        }
    }

    @ViewBuilder private var nodeView: some View {
        switch node {
        case .entry: Circle().fill(Theme.Palette.calories)
        case .imported, .open: Circle().strokeBorder(Color.secondary, lineWidth: 1.5)
        case .now: Circle().fill(.tint).overlay(Circle().stroke(.tint, lineWidth: 4).opacity(0.3))
        case .add: Image(systemName: "plus.circle.fill").resizable().foregroundStyle(.tint)
        case .none: Color.clear
        }
    }
}

struct TimelineVerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// A row on the rail: a time column, the rail, then the content.
struct TimelineRow<Content: View>: View {
    var time: Date?
    var timeText: String?
    var timeColor: Color = .secondary
    let rail: TimelineRail
    let content: Content

    @ScaledMetric(relativeTo: .caption) private var timeWidth: CGFloat = 56

    init(time: Date? = nil, timeText: String? = nil, timeColor: Color = .secondary, rail: TimelineRail, @ViewBuilder content: () -> Content) {
        self.time = time; self.timeText = timeText; self.timeColor = timeColor; self.rail = rail; self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xs) {
            timeLabel
                .font(Theme.Typography.caption.monospacedDigit())
                .foregroundStyle(timeColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: timeWidth, alignment: .trailing)
                .padding(.top, TimelineRail.nodeY - 8)
            Color.clear.frame(width: TimelineRail.width)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.Spacing.xs)
        }
        .padding(.trailing, Theme.Spacing.screenMargin)
        .background(alignment: .topLeading) {
            rail.frame(maxHeight: .infinity).padding(.leading, timeWidth + Theme.Spacing.xs)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var timeLabel: some View {
        if let time { Text(time, format: .dateTime.hour().minute()) } else { Text(timeText ?? " ") }
    }
}

// MARK: an entry

struct TimelineEntryContent: View {
    let entry: LogEntry

    var body: some View {
        let n = entry.nutrition
        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(entry.displayName).font(Theme.Typography.rowLabel).oneLineUnlessLargeText()
                Spacer(minLength: Theme.Spacing.xs)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                    Text(NumFmt.grouped(n.kcal)).metricValue(Theme.Typography.metricSmall)
                    Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(NumFmt.grouped(n.kcal)) calories")
            }
            HStack(spacing: Theme.Spacing.xs) {
                if let amount = entry.amountText { Text(amount).foregroundStyle(.secondary) }
                TimelineMacroText(n)
                if entry.isImported { Text("Health").foregroundStyle(.tertiary) }
            }
            .font(Theme.Typography.footnote)
        }
    }
}

/// "32P 40C 12F", each in its macro's colour.
struct TimelineMacroText: View {
    let n: Nutrition
    init(_ n: Nutrition) { self.n = n }
    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text("\(NumFmt.int(n.protein))P").foregroundStyle(Theme.Palette.protein)
            Text("\(NumFmt.int(n.carbs))C").foregroundStyle(Theme.Palette.carbs)
            Text("\(NumFmt.int(n.fat))F").foregroundStyle(Theme.Palette.fat)
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(NumFmt.int(n.protein)) grams protein, \(NumFmt.int(n.carbs)) carbs, \(NumFmt.int(n.fat)) fat")
    }
}

// MARK: the pinned day summary

/// The slim bar pinned above the feed: calories against the target, then protein, carbs and fat.
struct TimelineSummaryBar: View {
    let eaten: Nutrition
    let target: DailyTarget?

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                Text(NumFmt.grouped(eaten.kcal))
                    .metricValue(Theme.Typography.metric)
                    .animation(Theme.Motion.snappy, value: eaten.kcal)
                Text(target.map { "of \(NumFmt.grouped($0.kcal)) kcal" } ?? "kcal")
                    .font(Theme.Typography.unit).foregroundStyle(.secondary)
                Spacer(minLength: Theme.Spacing.xs)
                if let t = target {
                    let left = t.kcal - eaten.kcal
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xxs) {
                        Text(NumFmt.grouped(abs(left)))
                            .metricValue(Theme.Typography.metricSmall)
                            .foregroundStyle(left >= 0 ? Color.primary : Theme.Palette.caloriesOver)
                        Text(left >= 0 ? "left" : "over")
                            .font(Theme.Typography.unit)
                            .foregroundStyle(left >= 0 ? Color.secondary : Theme.Palette.caloriesOver)
                    }
                    .animation(Theme.Motion.snappy, value: left)
                }
            }
            if let t = target {
                TimelineMeter(value: eaten.kcal, target: t.kcal, color: eaten.kcal > t.kcal ? Theme.Palette.caloriesOver : Theme.Palette.calories)
            }
            HStack(spacing: Theme.Spacing.md) {
                macro("P", eaten.protein, target?.protein, Theme.Palette.protein)
                macro("C", eaten.carbs, target?.carbs, Theme.Palette.carbs)
                macro("F", eaten.fat, target?.fat, Theme.Palette.fat)
            }
        }
        .padding(.horizontal, Theme.Spacing.screenMargin)
        .padding(.top, Theme.Spacing.xs)
        .padding(.bottom, Theme.Spacing.sm)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ letter: String, _ value: Double, _ target: Double?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                Text(letter).font(Theme.Typography.caption.weight(.bold)).foregroundStyle(color)
                Text(target.map { "\(NumFmt.int(value))/\(NumFmt.int($0)) g" } ?? "\(NumFmt.int(value)) g")
                    .font(Theme.Typography.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(Theme.Motion.snappy, value: value)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            if let target { TimelineMeter(value: value, target: target, color: color, height: 3) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A thin progress line that stops at full.
struct TimelineMeter: View {
    let value: Double
    let target: Double
    let color: Color
    var height: CGFloat = 4

    var body: some View {
        Capsule().fill(color.opacity(0.22))
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule().fill(color)
                        .frame(width: g.size.width * min(1, max(0, target > 0 ? value / target : 0)))
                        .animation(Theme.Motion.snappy, value: value)
                }
            }
            .accessibilityHidden(true)
    }
}

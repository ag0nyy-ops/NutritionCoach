import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

// MARK: what the feed is made of

/// One row of the day's feed (from food log design 1). Meals and long gaps are soft markers on the rail, never boxes.
enum FoodLogFeedItem: Identifiable {
    /// A meal label where the meal changes, with that stretch's calories.
    case meal(Meal, kcal: Double, key: String)
    /// A quiet stretch of the day (2.5 h or more between two entries).
    case gap(minutes: Int, key: String)
    /// `showTime` is false for a food logged within 10 minutes of the one before it: they read as one moment.
    case entry(LogEntry, showTime: Bool)
    case empty(today: Bool)
    case now

    var id: String {
        switch self {
        case .meal(_, _, let key), .gap(_, let key): key
        case .entry(let e, _): e.id.uuidString
        case .empty: "empty"
        case .now: "now"
        }
    }

    /// Entries by time, a meal label where the meal changes, a gap marker for long quiet stretches, then "now" on today.
    static func feed(_ entries: [LogEntry], isToday: Bool) -> [FoodLogFeedItem] {
        let order = Dictionary(uniqueKeysWithValues: Meal.allCases.enumerated().map { ($0.element, $0.offset) })
        let sorted = entries.sorted { a, b in
            a.timestamp != b.timestamp ? a.timestamp < b.timestamp : (order[a.meal] ?? 0) < (order[b.meal] ?? 0)
        }
        // consecutive runs of one meal, so each label can carry its own calories
        var runs: [[LogEntry]] = []
        for e in sorted {
            if let last = runs.last?.last, last.meal == e.meal { runs[runs.count - 1].append(e) } else { runs.append([e]) }
        }
        var out: [FoodLogFeedItem] = []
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
        return out
    }

    static func gapText(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}

// MARK: the feed on the page

extension FoodLogPage {
    var feed: [FoodLogFeedItem] { FoodLogFeedItem.feed(shown, isToday: isToday) }

    var feedHeader: some View {
        let t = shown.totals
        return VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(isToday ? "Today's food" : "\(FoodLogDay.title(day))'s food")
                    .font(Theme.Typography.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.xs)
                if !shown.isEmpty {
                    Text("\(NumFmt.grouped(t.kcal)) kcal").font(Theme.Typography.unit).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if !shown.isEmpty, !swipeHintSeen {
                Label("Tap a food to change it. Swipe left to delete, right to log it again.", systemImage: "hand.draw")
                    .font(Theme.Typography.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.top, Theme.Spacing.sm)
    }

    @ViewBuilder func feedRow(_ item: FoodLogFeedItem, first: Bool) -> some View {
        switch item {
        case .meal(let m, let kcal, _):
            FoodLogRailRow(rail: FoodLogRail(node: .none, startsHere: first)) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Text(m.name).font(Theme.Typography.category).foregroundStyle(Theme.Palette.calories)
                    Text("\(NumFmt.grouped(kcal)) kcal").font(Theme.Typography.unit).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.top, Theme.Spacing.xs)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            .contextMenu {
                let rows = shown.filter { $0.meal == m }
                if !rows.isEmpty { Button("Copy \(m.name) to Another Day…", systemImage: "doc.on.doc") { actions.copyMeal(m, rows) } }
            }
        case .gap(let minutes, _):
            FoodLogRailRow(rail: FoodLogRail(node: .none, startsHere: first, dashed: true)) {
                Text("\(FoodLogFeedItem.gapText(minutes)) between")
                    .font(Theme.Typography.caption).foregroundStyle(.tertiary)
                    .padding(.vertical, Theme.Spacing.xxs)
            }
        case .entry(let e, let showTime):
            entryRow(e, showTime: showTime, first: first)
        case .empty(let today):
            FoodLogRailRow(rail: FoodLogRail(node: .open, startsHere: first, endsHere: !today)) {
                Text(today ? "Nothing logged yet today. Tap + on a food above to log it." : "Nothing logged on this day.")
                    .font(Theme.Typography.detail).foregroundStyle(.secondary)
            }
        case .now:
            TimelineView(.everyMinute) { ctx in
                FoodLogRailRow(time: ctx.date, timeColor: accent.color, rail: FoodLogRail(node: .now, startsHere: first, endsHere: true)) {
                    Text("Now").font(Theme.Typography.caption.weight(.semibold)).foregroundStyle(accent.color)
                }
            }
        }
    }

    private func entryRow(_ e: LogEntry, showTime: Bool, first: Bool) -> some View {
        FoodLogRailRow(time: showTime ? e.timestamp : nil, rail: FoodLogRail(node: e.isImported ? .imported : .entry, startsHere: first)) {
            FoodLogEntryContent(entry: e)
        }
        .onTapGesture { open(e) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("foodlog.entry")
        .accessibilityHint("Opens it to change it")
        .accessibilityAction(named: "Delete") { remove(e) }
        .accessibilityAction(named: "Log again") { if canRepeat(e) { again(e) } }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { remove(e) } label: { Label("Delete", systemImage: "trash") }
            Button { open(e) } label: { Label("Edit", systemImage: "pencil") }.tint(.blue)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if canRepeat(e) {
                Button { again(e) } label: { Label("Again", systemImage: "arrow.clockwise") }.tint(accent.color)
            }
        }
        .contextMenu {
            Button("Edit", systemImage: "pencil") { open(e) }
            if canRepeat(e) { Button("Log Again Now", systemImage: "arrow.clockwise") { again(e) } }
            if !e.isImported {
                Menu("Move to", systemImage: "arrow.turn.down.right") {
                    ForEach(Meal.allCases.filter { $0 != e.meal }, id: \.self) { m in
                        Button(m.name) { move(e, to: m) }
                    }
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { remove(e) }
        }
    }
}

// MARK: the rail

/// The line down the left of the feed, with the node for its row. Drawn behind each row at its full height, so the line runs unbroken.
struct FoodLogRail: View {
    enum Node: Equatable { case entry, imported, none, now, open }
    let node: Node
    /// No line above the node (the first row) or below it (the end of the feed).
    var startsHere = false
    var endsHere = false
    var dashed = false

    static let width: CGFloat = 18
    /// Where the node sits from the top of the row: level with the row's first line of text.
    static let nodeY: CGFloat = 22

    private var nodeSize: CGFloat {
        switch node { case .entry, .imported, .open: 10; case .now: 12; case .none: 0 }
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
            FoodLogVerticalLine()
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
        case .now: FoodLogNowDot()
        case .none: Color.clear
        }
    }
}

private struct FoodLogNowDot: View {
    @Environment(\.healthAccent) private var accent
    var body: some View {
        Circle().fill(accent.color).overlay(Circle().stroke(accent.color, lineWidth: 4).opacity(0.3))
    }
}

struct FoodLogVerticalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// A row on the rail: a time column, the rail, then the content.
struct FoodLogRailRow<Content: View>: View {
    var time: Date?
    var timeColor: Color = .secondary
    let rail: FoodLogRail
    let content: Content

    @ScaledMetric(relativeTo: .caption) private var timeWidth: CGFloat = 56

    init(time: Date? = nil, timeColor: Color = .secondary, rail: FoodLogRail, @ViewBuilder content: () -> Content) {
        self.time = time; self.timeColor = timeColor; self.rail = rail; self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xs) {
            Group {
                if let time { Text(time, format: .dateTime.hour().minute()) } else { Text(" ") }
            }
            .font(Theme.Typography.caption.monospacedDigit())
            .foregroundStyle(timeColor)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: timeWidth, alignment: .trailing)
            .padding(.top, FoodLogRail.nodeY - 8)
            Color.clear.frame(width: FoodLogRail.width)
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
}

// MARK: an entry

struct FoodLogEntryContent: View {
    let entry: LogEntry

    var body: some View {
        let n = entry.nutrition
        HStack(spacing: Theme.Spacing.xs) {
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Text(entry.displayName).font(Theme.Typography.rowLabel.weight(.medium)).oneLineUnlessLargeText()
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
                    FoodLogMacroText(n)
                    if entry.isImported { Text("Imported · \(entry.sourceName)").foregroundStyle(.tertiary).lineLimit(1) }
                }
                .font(Theme.Typography.footnote)
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .frame(minHeight: Theme.Spacing.rowMinHeight + Theme.Spacing.xs)
    }
}

/// "32P 40C 12F", each in its macro's colour.
struct FoodLogMacroText: View {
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

// MARK: undo

/// What the Undo bar can take back.
struct FoodLogUndo: Identifiable, Equatable {
    enum Kind: Equatable { case added(UUID), removed(UUID) }
    let id = UUID()
    var kind: Kind
    var title: String
    var detail: String
}

/// Pinned above the tab bar for six seconds after any add or delete. It replaces every "are you sure?".
struct FoodLogUndoBar: View {
    let undo: FoodLogUndo
    let onUndo: () -> Void
    @Environment(\.healthAccent) private var accent

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: isAdd ? "checkmark.circle.fill" : "trash.circle.fill")
                .font(.title3)
                .foregroundStyle(isAdd ? accent.color : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(undo.title).font(Theme.Typography.detail.weight(.semibold)).lineLimit(1)
                Text(undo.detail).font(Theme.Typography.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: Theme.Spacing.xs)
            Button("Undo", action: onUndo)
                .font(Theme.Typography.detail.weight(.bold))
                .buttonStyle(.borderless)
                .tint(accent.color)
                .frame(minWidth: Theme.Spacing.rowMinHeight + Theme.Spacing.md, minHeight: Theme.Spacing.rowMinHeight)
                .contentShape(Rectangle())
                .accessibilityIdentifier("foodlog.undo")
        }
        .padding(.leading, Theme.Spacing.md)
        .padding(.trailing, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }

    private var isAdd: Bool { if case .added = undo.kind { true } else { false } }
}

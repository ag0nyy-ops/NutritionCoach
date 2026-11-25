import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// One meal as a plate: its macro ring, its foods as chips, and a + that opens the add tray right on the plate.
struct PlateCard: View {
    let meal: Meal
    let entries: [LogEntry]
    /// Every entry on the day, so a chip dragged from another plate can be found.
    let allEntries: [LogEntry]
    let isNow: Bool
    let usual: [FoodItem]
    let yesterday: [LogEntry]

    @Environment(PlatesBoard.self) private var board
    @Environment(\.healthAccent) private var accent

    private var total: Nutrition { entries.totals }
    private var trayOpen: Bool { board.openTray == meal }
    private var hovering: Bool { board.hovering == meal }
    private var picked: LogEntry? { entries.first { $0.id == board.selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            header
            if entries.isEmpty {
                if !trayOpen { emptyHint }
            } else {
                FlowLayout(spacing: Theme.Spacing.xs, lineSpacing: Theme.Spacing.xs) {
                    ForEach(entries) { e in PlateChip(entry: e, isPicked: board.selected == e.id) }
                }
            }
            if let picked { PlateEntryEditor(entry: picked) }
            if trayOpen { PlateAddTray(meal: meal, usual: usual, yesterday: entries.isEmpty ? yesterday : []) }
            if let f = board.flash, f.meal == meal { flashLine(f) }
        }
        .healthCard()
        .overlay {
            Theme.Shapes.card
                .strokeBorder(hovering ? accent.color : (isNow ? Theme.Surface.separator : .clear), lineWidth: hovering ? 2.5 : 1)
        }
        .scaleEffect(hovering ? 1.015 : 1)
        .animation(Theme.Motion.snappy, value: hovering)
        .dropDestination(for: String.self) { ids, _ in
            board.hovering = nil
            return ids.contains { board.move(id: $0, to: meal, among: allEntries) }
        } isTargeted: { on in
            if on { board.hovering = meal } else if board.hovering == meal { board.hovering = nil }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: hovering) { _, on in on }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(meal.name), \(NumFmt.int(total.kcal)) kcal")
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            PlateRing(nutrition: total).frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(meal.name).font(Theme.Typography.cardTitle)
                    if isNow {
                        Text("Now").font(Theme.Typography.caption.weight(.semibold))
                            .padding(.horizontal, Theme.Spacing.xs).padding(.vertical, Theme.Spacing.hairline)
                            .background(accent.color.opacity(0.15), in: Capsule()).foregroundStyle(accent.color)
                    }
                }
                if entries.isEmpty {
                    Text("Nothing yet").font(Theme.Typography.detail).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: Theme.Spacing.xs) {
                        macro(total.protein, "P", Theme.Palette.protein)
                        macro(total.carbs, "C", Theme.Palette.carbs)
                        macro(total.fat, "F", Theme.Palette.fat)
                    }
                }
            }
            Spacer(minLength: Theme.Spacing.xs)
            Button { board.toggleTray(meal) } label: {
                Image(systemName: "plus").font(.title3.weight(.semibold))
                    .rotationEffect(.degrees(trayOpen ? 45 : 0))
                    .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight)
            }
            .buttonStyle(.glass)
            .tint(trayOpen ? .primary : accent.color)
            .accessibilityLabel(trayOpen ? "Close add for \(meal.name)" : "Add to \(meal.name)")
        }
    }

    /// A macro under the meal name: grams, then its letter in the macro color.
    private func macro(_ grams: Double, _ letter: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
            Text(NumFmt.int(grams)).font(Theme.Typography.unit).monospacedDigit().contentTransition(.numericText()).foregroundStyle(.secondary)
            Text(letter).font(Theme.Typography.caption.weight(.semibold)).foregroundStyle(color)
        }
    }

    private var emptyHint: some View {
        Text("Empty plate. Tap + to add, or drag a food here.")
            .font(Theme.Typography.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }

    private func flashLine(_ f: PlatesFlash) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(accent.color)
            Text(f.text).font(Theme.Typography.footnote.weight(.medium)).lineLimit(2)
            Spacer(minLength: Theme.Spacing.xxs)
            if f.canUndo {
                Button("Undo") { withAnimation(Theme.Motion.snappy) { board.undo() } }
                    .font(Theme.Typography.footnote.weight(.semibold)).buttonStyle(.borderless)
                    .frame(minHeight: Theme.Spacing.rowMinHeight)
            }
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .background(Theme.Surface.fill, in: Theme.Shapes.control)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

/// The plate's ring: where its calories come from, protein / carbs / fat as three arcs, total in the middle. Empty = a dashed plate.
struct PlateRing: View {
    let nutrition: Nutrition

    private var parts: [(Double, Color)] {
        let p = nutrition.protein * 4, c = nutrition.carbs * 4, f = nutrition.fat * 9
        let sum = p + c + f
        guard sum > 0 else { return [] }
        return [(p / sum, Theme.Palette.protein), (c / sum, Theme.Palette.carbs), (f / sum, Theme.Palette.fat)]
    }

    var body: some View {
        ZStack {
            if parts.isEmpty {
                Circle().strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            } else {
                Circle().strokeBorder(Theme.Surface.fill, lineWidth: 7)
                ForEach(Array(arcs.enumerated()), id: \.offset) { _, a in
                    Circle().trim(from: a.from, to: a.to)
                        .stroke(a.color, style: StrokeStyle(lineWidth: 7, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
                .padding(3.5)
            }
            VStack(spacing: -2) {
                Text(NumFmt.int(nutrition.kcal)).metricValue(.system(.subheadline, design: .rounded, weight: .bold))
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("kcal").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
            }
            .padding(10)
        }
        .animation(Theme.Motion.snappy, value: nutrition)
        .accessibilityHidden(true)
    }

    /// Consecutive arcs with a hair of space between them.
    private var arcs: [(from: Double, to: Double, color: Color)] {
        var start = 0.0
        var out: [(from: Double, to: Double, color: Color)] = []
        let gap = parts.filter { $0.0 > 0 }.count > 1 ? 0.012 : 0
        for (share, color) in parts where share > 0 {
            out.append((from: start, to: max(start, start + share - gap), color: color))
            start += share
        }
        return out
    }
}

/// A food on a plate. Tap to edit it on the plate, press and drag to put it on another plate.
struct PlateChip: View {
    let entry: LogEntry
    let isPicked: Bool
    @Environment(PlatesBoard.self) private var board
    @Environment(\.healthAccent) private var accent

    /// The macro that brings most of this food's calories, shown as its dot.
    private var lead: Color {
        let n = entry.nutrition
        let p = n.protein * 4, c = n.carbs * 4, f = n.fat * 9
        if p == 0, c == 0, f == 0 { return .secondary }
        return p >= c && p >= f ? Theme.Palette.protein : (c >= f ? Theme.Palette.carbs : Theme.Palette.fat)
    }

    var body: some View {
        Button { board.pick(entry) } label: { label }
            .buttonStyle(.plain)
            .draggable(entry.id.uuidString) { label.background(Theme.Surface.card, in: Capsule()) }
            .accessibilityLabel("\(entry.displayName), \(NumFmt.int(entry.nutrition.kcal)) kcal")
            .accessibilityHint("Edit, or drag to another meal")
    }

    private var label: some View {
        HStack(spacing: Theme.Spacing.xs) {
            if entry.isImported { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink) }
            else { Circle().fill(lead).frame(width: 7, height: 7) }
            Text(entry.displayName).font(Theme.Typography.detail.weight(.medium)).lineLimit(1).frame(maxWidth: 170, alignment: .leading)
            Text(NumFmt.int(entry.nutrition.kcal)).font(Theme.Typography.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .frame(minHeight: 36)
        .background(isPicked ? accent.color.opacity(0.15) : Theme.Surface.fill, in: Capsule())
        .overlay { if isPicked { Capsule().strokeBorder(accent.color, lineWidth: 1.5) } }
        .contentShape(Capsule())
    }
}

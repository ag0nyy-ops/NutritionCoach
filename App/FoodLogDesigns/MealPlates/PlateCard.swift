import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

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

    private var total: Nutrition { entries.totals }
    private var trayOpen: Bool { board.openTray == meal }
    private var hovering: Bool { board.hovering == meal }
    private var picked: LogEntry? { entries.first { $0.id == board.selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if entries.isEmpty {
                if !trayOpen { emptyHint }
            } else {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(entries) { e in PlateChip(entry: e, isPicked: board.selected == e.id) }
                }
            }
            if let picked { PlateEntryEditor(entry: picked) }
            if trayOpen { PlateAddTray(meal: meal, usual: usual, yesterday: entries.isEmpty ? yesterday : []) }
            if let f = board.flash, f.meal == meal { flashLine(f) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: PlatesStyle.plateRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PlatesStyle.plateRadius)
                .strokeBorder(hovering ? Color.actionGreen : (isNow ? Color.primary.opacity(0.12) : .clear), lineWidth: hovering ? 2.5 : 1)
        }
        .scaleEffect(hovering ? 1.015 : 1)
        .animation(.snappy, value: hovering)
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
        HStack(spacing: 14) {
            PlateRing(nutrition: total).frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(meal.name).font(.headline)
                    if isNow {
                        Text("Now").font(.caption2.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.actionGreen.opacity(0.18), in: Capsule()).foregroundStyle(Color.actionGreen)
                    }
                }
                Text(entries.isEmpty ? "Nothing yet" : "\(NumFmt.int(total.protein))P  \(NumFmt.int(total.carbs))C  \(NumFmt.int(total.fat))F")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button { board.toggleTray(meal) } label: {
                Image(systemName: "plus").font(.title3.weight(.semibold))
                    .rotationEffect(.degrees(trayOpen ? 45 : 0))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .tint(trayOpen ? .primary : .actionGreen)
            .accessibilityLabel(trayOpen ? "Close add for \(meal.name)" : "Add to \(meal.name)")
        }
    }

    private var emptyHint: some View {
        Text("Empty plate. Tap + to add, or drag a food here.")
            .font(.footnote).foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }

    private func flashLine(_ f: PlatesFlash) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.actionGreen)
            Text(f.text).font(.footnote.weight(.medium)).lineLimit(2)
            Spacer(minLength: 4)
            if f.canUndo {
                Button("Undo") { withAnimation(.snappy) { board.undo() } }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 12)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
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
        return [(p / sum, .protein), (c / sum, .carbs), (f / sum, .fat)]
    }

    var body: some View {
        ZStack {
            if parts.isEmpty {
                Circle().strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            } else {
                Circle().stroke(Color(.tertiarySystemFill), lineWidth: 7)
                ForEach(Array(arcs.enumerated()), id: \.offset) { _, a in
                    Circle().trim(from: a.from, to: a.to)
                        .stroke(a.color, style: StrokeStyle(lineWidth: 7, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
                .padding(3.5)
            }
            VStack(spacing: -2) {
                Text(NumFmt.int(nutrition.kcal)).font(.system(.subheadline, design: .rounded, weight: .bold)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1)
                Text("kcal").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
            }
            .padding(10)
        }
        .animation(.snappy, value: nutrition)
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

    /// The macro that brings most of this food's calories, shown as its dot.
    private var lead: Color {
        let n = entry.nutrition
        let p = n.protein * 4, c = n.carbs * 4, f = n.fat * 9
        if p == 0, c == 0, f == 0 { return .secondary }
        return p >= c && p >= f ? .protein : (c >= f ? .carbs : .fat)
    }

    var body: some View {
        Button { board.pick(entry) } label: { label }
            .buttonStyle(.plain)
            .draggable(entry.id.uuidString) { label.background(Color.card, in: Capsule()) }
            .accessibilityLabel("\(entry.displayName), \(NumFmt.int(entry.nutrition.kcal)) kcal")
            .accessibilityHint("Edit, or drag to another meal")
    }

    private var label: some View {
        HStack(spacing: 6) {
            if entry.isImported { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink) }
            else { Circle().fill(lead).frame(width: 7, height: 7) }
            Text(entry.displayName).font(.subheadline.weight(.medium)).lineLimit(1).frame(maxWidth: 170, alignment: .leading)
            Text(NumFmt.int(entry.nutrition.kcal)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .background(isPicked ? Color.actionGreen.opacity(0.22) : Color(.tertiarySystemFill), in: Capsule())
        .overlay { if isPicked { Capsule().strokeBorder(Color.actionGreen, lineWidth: 1.5) } }
        .contentShape(Capsule())
    }
}

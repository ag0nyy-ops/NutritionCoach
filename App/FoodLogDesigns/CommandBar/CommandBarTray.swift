import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// What the line is about to log, right above the bar: one row per food with its match, the quick add if there is one, and the Log button.
/// Tap a match to see the other matches in place; tap the dot to leave a food out.
struct CommandBarTray: View {
    let model: CommandBarModel
    let meal: Meal
    let onLog: () -> Void
    @Environment(\.healthAccent) private var accent
    @State private var expanded: CommandDraft.ID?

    /// The include dot's width; rows and the options under them line up after it.
    private static let dot: CGFloat = 28
    private var textInset: CGFloat { Theme.Spacing.sm + Self.dot + Theme.Spacing.sm }

    var body: some View {
        VStack(spacing: 0) {
            if model.drafts.count + (model.quickAdd == nil ? 0 : 1) > 4 {
                ScrollView { rows }.frame(maxHeight: 260)
            } else {
                rows
            }
            Divider().padding(.horizontal, Theme.Spacing.sm)
            logButton.padding(Theme.Spacing.sm)
        }
        .background(Theme.Surface.card, in: Theme.Shapes.card)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.drafts) { d in
                draftRow(d)
                if expanded == d.id, !d.options.isEmpty { options(d) }
                Divider().padding(.leading, textInset)
            }
            if let q = model.quickAdd { quickAddRow(q) }
            if model.drafts.isEmpty, model.quickAdd == nil {
                Text(model.settled ? "Type a food, an amount, or \"500 kcal\"." : "Reading…")
                    .font(Theme.Typography.detail).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.Spacing.sm)
            }
        }
    }

    private func draftRow(_ d: CommandDraft) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button { model.toggle(d.id) } label: {
                Image(systemName: d.ready ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(d.ready ? accent.color : Color.secondary)
                    .frame(width: Self.dot, height: Self.dot)
            }
            .buttonStyle(.plain)
            .disabled(d.match == nil)
            .accessibilityLabel(d.ready ? "Included" : "Left out")
            .accessibilityHint("Includes or leaves out \(d.item.query)")

            Button { withAnimation(Theme.Motion.snappy) { expanded = expanded == d.id ? nil : d.id } } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                        if d.searching {
                            Text(d.item.query).font(Theme.Typography.rowLabel).foregroundStyle(.secondary)
                            Text("Matching…").font(Theme.Typography.footnote).foregroundStyle(.secondary)
                        } else if let c = d.match {
                            HStack(spacing: Theme.Spacing.xxs) {
                                Text(c.name).font(Theme.Typography.rowLabel).oneLineUnlessLargeText()
                                if d.options.count > 1 {
                                    Image(systemName: expanded == d.id ? "chevron.up" : "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                                }
                            }
                            Text([d.amountText, c.brand.isEmpty ? nil : c.brand, origin(c)].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.Typography.footnote).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text("No match for \"\(d.item.query)\"").font(Theme.Typography.rowLabel)
                            Text("Try other words, or scan it.").font(Theme.Typography.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: Theme.Spacing.xs)
                    if d.match != nil, !d.searching {
                        VStack(alignment: .trailing, spacing: Theme.Spacing.hairline) {
                            Text(NumFmt.grouped(d.nutrition.kcal)).metricValue(Theme.Typography.metricSmall)
                            Text(NumFmt.macros(d.nutrition)).font(Theme.Typography.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    } else if d.searching {
                        ProgressView().controlSize(.small)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(d.options.count < 2)
            .accessibilityHint("Shows other matches")
        }
        .padding(.horizontal, Theme.Spacing.sm).padding(.vertical, Theme.Spacing.xs)
        .opacity(d.included || d.searching ? 1 : 0.5)
    }

    /// The other matches, in place under the row.
    private func options(_ d: CommandDraft) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(d.options.enumerated()), id: \.element.id) { i, c in
                Button {
                    model.choose(i, for: d.id)
                    withAnimation(Theme.Motion.snappy) { expanded = nil }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: i == d.pick ? "largecircle.fill.circle" : "circle").foregroundStyle(i == d.pick ? accent.color : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name).font(Theme.Typography.detail).lineLimit(1)
                            Text([c.brand.isEmpty ? nil : c.brand, origin(c), c.servingLabel].compactMap { $0 }.joined(separator: " · "))
                                .font(Theme.Typography.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(NumFmt.grouped(kcal(d, c))).font(Theme.Typography.detail).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.vertical, Theme.Spacing.xs)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, textInset).padding(.trailing, Theme.Spacing.sm).padding(.bottom, Theme.Spacing.xs)
        .transition(.opacity)
    }

    private func quickAddRow(_ q: Nutrition) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "bolt.fill").foregroundStyle(Theme.Palette.calories).frame(width: Self.dot, height: Self.dot)
            VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                Text("Quick add").font(Theme.Typography.rowLabel)
                Text("Calories and macros only").font(Theme.Typography.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: Theme.Spacing.hairline) {
                Text(NumFmt.grouped(q.kcal)).metricValue(Theme.Typography.metricSmall)
                Text(NumFmt.macros(q)).font(Theme.Typography.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.horizontal, Theme.Spacing.sm).padding(.vertical, Theme.Spacing.xs)
    }

    private var logButton: some View {
        let n = model.readyCount, total = model.readyTotal
        return Button(action: onLog) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(n == 0 ? "Nothing to log yet" : "Log \(n == 1 ? "1 item" : "\(n) items") to \(meal.name)")
                Spacer(minLength: Theme.Spacing.xs)
                if n > 0 { Text("\(NumFmt.grouped(total.kcal)) kcal").metricValue(Theme.Typography.metricSmall) }
                Image(systemName: "return")
            }
        }
        .buttonStyle(.healthPrimary)
        .disabled(n == 0 && model.settled)
    }

    private func origin(_ c: FoodCandidate) -> String? {
        if c.isFavorite { return "Favorite" }
        if c.useCount > 0 { return "Yours" }
        return c.source == .custom || c.source == .recipe ? c.source.label : nil
    }

    private func kcal(_ d: CommandDraft, _ c: FoodCandidate) -> Double {
        let g = DescribeResolver.grams(for: d.item, matched: c).grams
        return c.per100g.forGrams(g).kcal
    }
}

/// Logged foods you can add again with one tap, shown when the bar is focused and empty.
struct CommandBarRecents: View {
    let foods: [FoodItem]
    let onLog: (FoodItem) -> Void
    @Environment(\.healthAccent) private var accent

    var body: some View {
        if !foods.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(foods) { f in
                        Button { onLog(f) } label: {
                            HStack(spacing: Theme.Spacing.xxs) {
                                Image(systemName: "plus").font(.caption.weight(.bold)).foregroundStyle(accent.color)
                                Text(f.name).lineLimit(1)
                            }
                            .font(Theme.Typography.detail)
                            .padding(.horizontal, Theme.Spacing.sm).frame(height: 32)
                            .background(Theme.Surface.card, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Log \(f.name) again")
                    }
                }
                .padding(.horizontal, Theme.Spacing.hairline)
            }
            .transition(.opacity)
        }
    }
}

/// A one-line note above the bar (logged, back on today), with an optional action. Never a popup.
struct CommandBarNote: View {
    let text: String
    let symbol: String
    let action: (label: String, run: () -> Void)?
    let onClose: () -> Void
    @Environment(\.healthAccent) private var accent

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: symbol).foregroundStyle(accent.color)
            Text(text).font(Theme.Typography.detail).lineLimit(2)
            Spacer(minLength: Theme.Spacing.xxs)
            if let action { Button(action.label, action: action.run).font(Theme.Typography.detail.weight(.semibold)) }
            Button(action: onClose) { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 28, height: 28) }
                .buttonStyle(.plain).accessibilityLabel("Dismiss")
        }
        .padding(.leading, Theme.Spacing.sm).padding(.trailing, Theme.Spacing.xxs).padding(.vertical, Theme.Spacing.xxs)
        .background(Theme.Surface.card, in: Capsule())
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

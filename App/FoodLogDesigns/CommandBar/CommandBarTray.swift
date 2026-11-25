import SwiftUI
import NutritionCore
import NutritionModels

/// What the line is about to log, right above the bar: one row per food with its match, the quick add if there is one, and the Log button.
/// Tap a match to see the other matches in place; tap the dot to leave a food out.
struct CommandBarTray: View {
    let model: CommandBarModel
    let meal: Meal
    let onLog: () -> Void
    @State private var expanded: CommandDraft.ID?

    var body: some View {
        VStack(spacing: 0) {
            if model.drafts.count + (model.quickAdd == nil ? 0 : 1) > 4 {
                ScrollView { rows }.frame(maxHeight: 260)
            } else {
                rows
            }
            Divider().padding(.horizontal, 12)
            logButton.padding(10)
        }
        .background(Color.card, in: .rect(cornerRadius: 22))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.drafts) { d in
                draftRow(d)
                if expanded == d.id, !d.options.isEmpty { options(d) }
                Divider().padding(.leading, 44)
            }
            if let q = model.quickAdd { quickAddRow(q) }
            if model.drafts.isEmpty, model.quickAdd == nil {
                Text(model.settled ? "Type a food, an amount, or \"500 kcal\"." : "Reading…")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
        }
    }

    private func draftRow(_ d: CommandDraft) -> some View {
        HStack(spacing: 10) {
            Button { model.toggle(d.id) } label: {
                Image(systemName: d.ready ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(d.ready ? Color.actionGreen : .secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .disabled(d.match == nil)
            .accessibilityLabel(d.ready ? "Included" : "Left out")
            .accessibilityHint("Includes or leaves out \(d.item.query)")

            Button { withAnimation(.snappy) { expanded = expanded == d.id ? nil : d.id } } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        if d.searching {
                            Text(d.item.query).foregroundStyle(.secondary)
                            Text("Matching…").font(.footnote).foregroundStyle(.secondary)
                        } else if let c = d.match {
                            HStack(spacing: 4) {
                                Text(c.name).oneLineUnlessLargeText()
                                if d.options.count > 1 {
                                    Image(systemName: expanded == d.id ? "chevron.up" : "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                                }
                            }
                            Text([d.amountText, c.brand.isEmpty ? nil : c.brand, origin(c)].compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text("No match for \"\(d.item.query)\"")
                            Text("Try other words, or scan it.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if d.match != nil, !d.searching {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(NumFmt.grouped(d.nutrition.kcal)).monospacedDigit()
                            Text(NumFmt.macros(d.nutrition)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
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
        .padding(.horizontal, 10).padding(.vertical, 8)
        .opacity(d.included || d.searching ? 1 : 0.5)
    }

    /// The other matches, in place under the row.
    private func options(_ d: CommandDraft) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(d.options.enumerated()), id: \.element.id) { i, c in
                Button {
                    model.choose(i, for: d.id)
                    withAnimation(.snappy) { expanded = nil }
                } label: {
                    HStack {
                        Image(systemName: i == d.pick ? "largecircle.fill.circle" : "circle").foregroundStyle(i == d.pick ? Color.actionGreen : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name).font(.subheadline).lineLimit(1)
                            Text([c.brand.isEmpty ? nil : c.brand, origin(c), c.servingLabel].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(NumFmt.grouped(kcal(d, c))).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 48).padding(.trailing, 10).padding(.bottom, 6)
        .transition(.opacity)
    }

    private func quickAddRow(_ q: Nutrition) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.fill").foregroundStyle(Color.calories).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Quick add")
                Text("Calories and macros only").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(NumFmt.grouped(q.kcal)).monospacedDigit()
                Text(NumFmt.macros(q)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
    }

    private var logButton: some View {
        let n = model.readyCount, total = model.readyTotal
        return Button(action: onLog) {
            HStack {
                Text(n == 0 ? "Nothing to log yet" : "Log \(n == 1 ? "1 item" : "\(n) items") to \(meal.name)")
                Spacer()
                if n > 0 { Text("\(NumFmt.grouped(total.kcal)) kcal").monospacedDigit() }
                Image(systemName: "return")
            }
            .font(.body.weight(.semibold))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent).tint(.actionGreen)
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

    var body: some View {
        if !foods.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(foods) { f in
                        Button { onLog(f) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus").font(.caption.weight(.bold))
                                Text(f.name).lineLimit(1)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(Color.card, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Log \(f.name) again")
                    }
                }
                .padding(.horizontal, 2)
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

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(Color.actionGreen)
            Text(text).font(.subheadline).lineLimit(2)
            Spacer(minLength: 4)
            if let action { Button(action.label, action: action.run).font(.subheadline.weight(.semibold)) }
            Button(action: onClose) { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 28, height: 28) }
                .buttonStyle(.plain).accessibilityLabel("Dismiss")
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 4)
        .background(Color.card, in: Capsule())
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

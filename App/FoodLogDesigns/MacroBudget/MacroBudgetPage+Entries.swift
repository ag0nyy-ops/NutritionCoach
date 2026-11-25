import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// The day's entries, folded into one line until you open them. Removing one asks inline, on the row itself.
extension MacroBudgetPage {
    var entriesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Theme.Motion.snappy) { showEntries.toggle() }
                confirmRemove = nil
                actions.touch()
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                        Text(isToday ? "Logged today" : "Logged \(MB4Day.title(day))").font(Theme.Typography.cardTitle)
                        Text(entriesSummary).font(Theme.Typography.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: Theme.Spacing.xxs)
                    Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(showEntries ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(showEntries ? "Hides the entries" : "Shows the entries")
            .accessibilityIdentifier("mb4.entries")

            if showEntries, !entries.isEmpty {
                ForEach(Meal.allCases, id: \.self) { m in
                    let rows = entries.filter { $0.meal == m }
                    if !rows.isEmpty {
                        HStack {
                            Text(m.name).font(Theme.Typography.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(NumFmt.grouped(rows.totals.kcal)) kcal").font(Theme.Typography.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.top, Theme.Spacing.md).padding(.bottom, Theme.Spacing.hairline)
                        ForEach(rows) { entryRow($0) }
                    }
                }
            }
        }
        .healthCard()
    }

    private var entriesSummary: String {
        guard !entries.isEmpty else { return "Nothing yet" }
        let t = entries.totals
        return "\(entries.count) \(entries.count == 1 ? "item" : "items") · \(NumFmt.grouped(t.kcal)) kcal · \(NumFmt.macros(t))"
    }

    @ViewBuilder private func entryRow(_ e: LogEntry) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            if confirmRemove == e.id {
                Text("Remove \(e.displayName)?").font(Theme.Typography.detail).lineLimit(2)
                Spacer(minLength: Theme.Spacing.xxs)
                Button("Keep") { withAnimation(Theme.Motion.snappy) { confirmRemove = nil } }.buttonStyle(.bordered).tint(.primary)
                Button("Remove", role: .destructive) { withAnimation(Theme.Motion.snappy) { remove(e) } }.buttonStyle(.borderedProminent).tint(.red)
            } else {
                Button { openEntry(e) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                            Text(e.displayName).font(Theme.Typography.rowLabel).oneLineUnlessLargeText()
                            if !e.detailText.isEmpty { Text(e.detailText).font(Theme.Typography.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: Theme.Spacing.xxs)
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                            Text(NumFmt.grouped(e.nutrition.kcal)).metricValue(Theme.Typography.metricSmall)
                            Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(e.isImported)
                Button { withAnimation(Theme.Motion.snappy) { confirmRemove = e.id }; actions.touch() } label: {
                    Image(systemName: "minus.circle").font(.title3).foregroundStyle(.secondary)
                        .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(e.displayName)")
            }
        }
        .frame(minHeight: Theme.Spacing.rowMinHeight)
    }

    private func openEntry(_ e: LogEntry) {
        if e.food == nil, e.quickAdd != nil { actions.open(.quickEdit(e)) }
        else if e.food != nil { actions.open(.detail(FoodDetailTarget(entry: e))) }
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// The day's entries, folded into one line until you open them. Removing one asks inline, on the row itself.
extension MacroBudgetPage {
    var entriesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { showEntries.toggle() }
                confirmRemove = nil
                actions.touch()
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isToday ? "Logged today" : "Logged \(MB4Day.title(day))").font(.headline)
                        Text(entriesSummary).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: 4)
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
                            Text(m.name).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(NumFmt.grouped(rows.totals.kcal)) kcal").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.top, 14).padding(.bottom, 2)
                        ForEach(rows) { entryRow($0) }
                    }
                }
            }
        }
        .foodCard(padding: 16)
    }

    private var entriesSummary: String {
        guard !entries.isEmpty else { return "Nothing yet" }
        let t = entries.totals
        return "\(entries.count) \(entries.count == 1 ? "item" : "items") · \(NumFmt.grouped(t.kcal)) kcal · \(NumFmt.macros(t))"
    }

    @ViewBuilder private func entryRow(_ e: LogEntry) -> some View {
        HStack(spacing: 8) {
            if confirmRemove == e.id {
                Text("Remove \(e.displayName)?").font(.subheadline).lineLimit(2)
                Spacer(minLength: 4)
                Button("Keep") { withAnimation(.snappy) { confirmRemove = nil } }.buttonStyle(.bordered).tint(.primary)
                Button("Remove", role: .destructive) { withAnimation(.snappy) { remove(e) } }.buttonStyle(.borderedProminent).tint(.red)
            } else {
                Button { openEntry(e) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.displayName).oneLineUnlessLargeText()
                            if !e.detailText.isEmpty { Text(e.detailText).font(.footnote).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 4)
                        Text(NumFmt.grouped(e.nutrition.kcal)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(e.isImported)
                Button { withAnimation(.snappy) { confirmRemove = e.id }; actions.touch() } label: {
                    Image(systemName: "minus.circle").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(e.displayName)")
            }
        }
        .frame(minHeight: 44)
    }

    private func openEntry(_ e: LogEntry) {
        if e.food == nil, e.quickAdd != nil { actions.open(.quickEdit(e)) }
        else if e.food != nil { actions.open(.detail(FoodDetailTarget(entry: e))) }
    }
}

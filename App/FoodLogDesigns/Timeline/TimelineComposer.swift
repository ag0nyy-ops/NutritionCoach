import SwiftUI
import NutritionCore
import NutritionModels
import HealthDesign

/// The end of the feed, where the next food goes: one field matched against the food database as you type ("2 eggs" logs two eggs),
/// barcode and label scanning beside it, and your recent foods as one-tap chips while it's empty. Confirmations are inline, never a popup.
struct TimelineComposer: View {
    @Bindable var search: FoodSearchModel
    let meal: Meal
    @Binding var mealOverride: Meal?
    let recents: [FoodItem]
    let lastAdded: LogEntry?
    let portion: (FoodCandidate) -> Portion?
    let onLog: (FoodCandidate) -> Void
    let onLogAgain: (FoodItem) -> Void
    let onDetail: (FoodCandidate) -> Void
    let onScan: (ScanMode) -> Void
    let onMore: () -> Void
    let onUndo: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.healthAccent) private var accent

    init(search: FoodSearchModel, meal: Meal, mealOverride: Binding<Meal?>, recents: [FoodItem], lastAdded: LogEntry?,
         portion: @escaping (FoodCandidate) -> Portion?, onLog: @escaping (FoodCandidate) -> Void, onLogAgain: @escaping (FoodItem) -> Void,
         onDetail: @escaping (FoodCandidate) -> Void, onScan: @escaping (ScanMode) -> Void, onMore: @escaping () -> Void, onUndo: @escaping () -> Void) {
        _search = Bindable(search); self.meal = meal; _mealOverride = mealOverride; self.recents = recents; self.lastAdded = lastAdded
        self.portion = portion; self.onLog = onLog; self.onLogAgain = onLogAgain; self.onDetail = onDetail
        self.onScan = onScan; self.onMore = onMore; self.onUndo = onUndo
    }

    private var typing: Bool { search.query.trimmingCharacters(in: .whitespaces).count >= 2 }

    /// The barcode hit (a typed or pasted code) first, then the ranked foods; six at most, so the feed stays the page.
    private var hits: [FoodCandidate] {
        var seen = Set<String>()
        return ([search.barcodeHit].compactMap { $0 } + search.foods).filter { seen.insert($0.id).inserted }.prefix(6).map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let e = lastAdded { addedStrip(e) }
            field
            if typing { results } else if !recents.isEmpty { recentChips }
            HStack {
                Menu {
                    Picker("Meal", selection: Binding(get: { meal }, set: { mealOverride = $0 })) {
                        ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                } label: {
                    Label("Adds to \(meal.name)", systemImage: "fork.knife").font(Theme.Typography.footnote.weight(.medium))
                }
                .tint(.secondary)
                .accessibilityIdentifier("timeline.meal")
                Spacer()
                Button("More ways to add", action: onMore)
                    .font(Theme.Typography.footnote.weight(.medium))
                    .tint(.secondary)
                    .accessibilityIdentifier("timeline.more")
            }
            .buttonStyle(.borderless)
        }
        .animation(Theme.Motion.snappy, value: typing)
        .animation(Theme.Motion.snappy, value: lastAdded?.id)
    }

    private var field: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Log a food: \"2 eggs\", \"oatmeal\"", text: $search.query)
                .focused($focused)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { if let top = hits.first { onLog(top) } }
                .accessibilityIdentifier("timeline.field")
            if !search.query.isEmpty {
                Button { search.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .accessibilityLabel("Clear")
            }
            Button { focused = false; onScan(.barcode) } label: { Image(systemName: "barcode.viewfinder").font(.title3) }
                .accessibilityLabel("Scan a barcode")
                .accessibilityIdentifier("timeline.scanBarcode")
            Button { focused = false; onScan(.label) } label: { Image(systemName: "text.viewfinder").font(.title3) }
                .accessibilityLabel("Scan a nutrition label")
                .accessibilityIdentifier("timeline.scanLabel")
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(minHeight: Theme.Spacing.rowMinHeight)
        .background(Theme.Surface.card, in: Theme.Shapes.control)
    }

    @ViewBuilder private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(hits) { c in
                resultRow(c)
                if c.id != hits.last?.id { Divider().padding(.leading, Theme.Spacing.md) }
            }
            if hits.isEmpty {
                HStack(spacing: Theme.Spacing.xs) {
                    if search.loading { ProgressView().controlSize(.small); Text("Searching…") } else { Text("No match. Try fewer words, or scan it.") }
                }
                .font(Theme.Typography.detail).foregroundStyle(.secondary)
                .padding(Theme.Spacing.md)
            }
            if search.offline {
                Text(FoodRowText.friendly(search.errors)).font(Theme.Typography.footnote).foregroundStyle(.secondary).padding(Theme.Spacing.md)
            }
        }
        .background(Theme.Surface.card, in: Theme.Shapes.card)
    }

    private func resultRow(_ c: FoodCandidate) -> some View {
        let applied = search.applied(c), last = portion(c)
        return HStack(spacing: Theme.Spacing.sm) {
            Button { onDetail(c) } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                        Text(c.name).font(Theme.Typography.rowLabel).oneLineUnlessLargeText()
                        Text(FoodRowText.subtitle(c, portion: last, applied: applied))
                            .font(Theme.Typography.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: Theme.Spacing.xs)
                    Text(FoodRowText.kcal(c, portion: last, applied: applied))
                        .font(Theme.Typography.unit).monospacedDigit().foregroundStyle(.secondary)
                }
                .frame(minHeight: Theme.Spacing.rowMinHeight)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Opens it to change the amount")
            Button { onLog(c) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                .foregroundStyle(accent.color)
                .accessibilityLabel("Log \(c.name)")
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.xxs)
    }

    private var recentChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(recents) { f in
                    Button { onLogAgain(f) } label: {
                        HStack(spacing: Theme.Spacing.xxs) {
                            Image(systemName: "plus").font(Theme.Typography.caption.weight(.bold)).foregroundStyle(accent.color)
                            Text(f.name).lineLimit(1)
                        }
                        .font(Theme.Typography.detail)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.xs)
                        .background(Theme.Surface.card, in: Capsule())
                    }
                    .buttonStyle(.borderless)
                    .tint(.primary)
                    .accessibilityLabel("Log \(f.name) again")
                }
            }
        }
        .scrollClipDisabled()
    }

    private func addedStrip(_ e: LogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(accent.color)
            Text("Added \(e.displayName)").lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.hairline) {
                Text(NumFmt.grouped(e.nutrition.kcal)).metricValue(Theme.Typography.metricSmall)
                Text("kcal").font(Theme.Typography.unit).foregroundStyle(.secondary)
            }
            .layoutPriority(1)
            Spacer(minLength: Theme.Spacing.xs)
            Button("Undo", action: onUndo).fontWeight(.semibold).buttonStyle(.borderless).tint(accent.color)
                .accessibilityIdentifier("timeline.undo")
        }
        .font(Theme.Typography.detail)
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, Theme.Spacing.xs)
        .frame(minHeight: Theme.Spacing.rowMinHeight)
        .background(accent.color.opacity(0.12), in: Theme.Shapes.tile)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

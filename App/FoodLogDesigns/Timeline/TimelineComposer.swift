import SwiftUI
import NutritionCore
import NutritionModels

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
        VStack(alignment: .leading, spacing: 10) {
            if let e = lastAdded { addedStrip(e) }
            field
            if typing { results } else if !recents.isEmpty { recentChips }
            HStack {
                Menu {
                    Picker("Meal", selection: Binding(get: { meal }, set: { mealOverride = $0 })) {
                        ForEach(Meal.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                } label: {
                    Label("Adds to \(meal.name)", systemImage: "fork.knife").font(.caption.weight(.medium))
                }
                .tint(.secondary)
                .accessibilityIdentifier("timeline.meal")
                Spacer()
                Button("More ways to add", action: onMore)
                    .font(.caption.weight(.medium))
                    .tint(.secondary)
                    .accessibilityIdentifier("timeline.more")
            }
            .buttonStyle(.borderless)
        }
        .animation(.snappy, value: typing)
        .animation(.snappy, value: lastAdded?.id)
    }

    private var field: some View {
        HStack(spacing: 10) {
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
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.card, in: .capsule)
    }

    @ViewBuilder private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(hits) { c in
                resultRow(c)
                if c.id != hits.last?.id { Divider().padding(.leading, 12) }
            }
            if hits.isEmpty {
                HStack(spacing: 8) {
                    if search.loading { ProgressView().controlSize(.small); Text("Searching…") } else { Text("No match. Try fewer words, or scan it.") }
                }
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(12)
            }
            if search.offline {
                Text(FoodRowText.friendly(search.errors)).font(.caption).foregroundStyle(.secondary).padding(12)
            }
        }
        .background(Color.card, in: .rect(cornerRadius: 16))
    }

    private func resultRow(_ c: FoodCandidate) -> some View {
        let applied = search.applied(c), last = portion(c)
        return HStack(spacing: 10) {
            Button { onDetail(c) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.subheadline).oneLineUnlessLargeText()
                        Text(FoodRowText.subtitle(c, portion: last, applied: applied))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(FoodRowText.kcal(c, portion: last, applied: applied))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .accessibilityHint("Opens it to change the amount")
            Button { onLog(c) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                .foregroundStyle(Color.actionGreen)
                .accessibilityLabel("Log \(c.name)")
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var recentChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recents) { f in
                    Button { onLogAgain(f) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.caption.weight(.bold)).foregroundStyle(Color.actionGreen)
                            Text(f.name).lineLimit(1)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.card, in: .capsule)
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
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.actionGreen)
            Text("Added \(e.displayName)").lineLimit(1)
            Text("\(NumFmt.grouped(e.nutrition.kcal)) kcal").foregroundStyle(.secondary).monospacedDigit()
            Spacer(minLength: 6)
            Button("Undo", action: onUndo).fontWeight(.semibold).buttonStyle(.borderless).tint(.actionGreen)
                .accessibilityIdentifier("timeline.undo")
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.actionGreen.opacity(0.12), in: .rect(cornerRadius: 14))
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

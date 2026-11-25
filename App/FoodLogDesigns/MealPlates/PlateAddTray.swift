import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// The add tray that opens on a plate: type a food (matched live against your foods and the food database, "2 eggs" works),
/// scan a barcode or a label, or tap something you usually have at this meal. Each add lands on this plate and the tray stays open for the next.
struct PlateAddTray: View {
    let meal: Meal
    let usual: [FoodItem]
    let yesterday: [LogEntry]

    @Environment(PlatesBoard.self) private var board
    @Environment(\.healthAccent) private var accent
    @Query(sort: \FoodItem.useCount, order: .reverse) private var library: [FoodItem]
    @State private var model = FoodSearchModel()
    @FocusState private var focused: Bool

    private var typed: Bool { model.query.trimmingCharacters(in: .whitespaces).count >= 2 }
    private var hits: [FoodCandidate] {
        var out = model.barcodeHit.map { [$0] } ?? []
        for c in model.foods where !out.contains(where: { $0.id == c.id }) { out.append(c) }
        return Array(out.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            entryRow
            if typed { results } else { shortcuts }
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.Surface.inset, in: Theme.Shapes.tile)
        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        .task(id: model.query) { await model.fetch(library: library.map { FoodRepository.candidate($0) }) }
        .onAppear { focused = usual.isEmpty && yesterday.isEmpty }
    }

    private var entryRow: some View {
        HStack(spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Add to \(meal.name), like 2 eggs", text: $model.query)
                    .focused($focused)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .onSubmit { if let first = hits.first { add(first) } }
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                        .buttonStyle(.plain).accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, Theme.Spacing.sm).frame(minHeight: Theme.Spacing.rowMinHeight)
            .background(Theme.Surface.fill, in: Capsule())

            scanButton("barcode.viewfinder", "Scan a barcode", .barcode)
            scanButton("text.viewfinder", "Scan a nutrition label", .label)
        }
    }

    private func scanButton(_ symbol: String, _ label: String, _ mode: ScanMode) -> some View {
        Button { focused = false; board.openScanner(mode, meal: meal) } label: {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight)
        }
        .buttonStyle(.glass)
        .tint(.primary)
        .accessibilityLabel(label)
    }

    // MARK: typed

    @ViewBuilder private var results: some View {
        if hits.isEmpty {
            HStack(spacing: Theme.Spacing.xs) {
                if model.loading { ProgressView().controlSize(.small) }
                Text(model.loading ? "Looking…" : "No match for \"\(model.query)\". Try fewer words, or scan it.")
                    .font(Theme.Typography.footnote).foregroundStyle(.secondary)
            }
            .frame(minHeight: 36)
        } else {
            VStack(spacing: 0) {
                ForEach(hits) { c in
                    resultRow(c)
                    if c.id != hits.last?.id { Divider().padding(.leading, Theme.Spacing.xxs) }
                }
            }
            if model.offline { Text(FoodRowText.friendly(model.errors)).font(Theme.Typography.caption).foregroundStyle(.secondary) }
        }
    }

    private func resultRow(_ c: FoodCandidate) -> some View {
        let applied = model.applied(c)
        return Button { add(c) } label: {
            HStack(spacing: Theme.Spacing.sm) {
                VStack(alignment: .leading, spacing: Theme.Spacing.hairline) {
                    Text(c.name).font(Theme.Typography.detail.weight(.medium)).oneLineUnlessLargeText()
                    Text(FoodRowText.subtitle(c, portion: c.localID.flatMap(portion(for:)), applied: applied))
                        .font(Theme.Typography.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: Theme.Spacing.xs)
                Text(FoodRowText.kcal(c, portion: c.localID.flatMap(portion(for:)), applied: applied))
                    .font(Theme.Typography.footnote).monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(accent.color)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(c.name) to \(meal.name)")
    }

    /// For a food already in your library: the amount it will log (what you had last time).
    private func portion(for id: UUID) -> Portion? {
        library.first { $0.id == id }.map { FoodRepository.defaultPortion($0) }
    }

    // MARK: empty field

    @ViewBuilder private var shortcuts: some View {
        if !yesterday.isEmpty {
            Button { withAnimation(Theme.Motion.snappy) { board.copy(yesterday, to: meal) } } label: {
                Label("Same as yesterday · \(yesterday.count) \(yesterday.count == 1 ? "food" : "foods"), \(NumFmt.grouped(yesterday.totals.kcal)) kcal",
                      systemImage: "arrow.uturn.backward")
                    .font(Theme.Typography.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: Theme.Spacing.rowMinHeight, alignment: .leading)
            }
            .buttonStyle(.borderless)
        }
        if !usual.isEmpty {
            Text("Usual for \(meal.name)").font(Theme.Typography.footnote.weight(.semibold)).foregroundStyle(.secondary)
            FlowLayout(spacing: Theme.Spacing.xs, lineSpacing: Theme.Spacing.xs) {
                ForEach(usual) { f in
                    Button { withAnimation(Theme.Motion.snappy) { board.logAgain(f, meal: meal) } } label: {
                        HStack(spacing: Theme.Spacing.xxs) {
                            Image(systemName: "plus").font(.caption2.weight(.bold)).foregroundStyle(accent.color)
                            Text(f.name).font(Theme.Typography.detail).lineLimit(1).frame(maxWidth: 160, alignment: .leading)
                        }
                        .padding(.horizontal, Theme.Spacing.sm).frame(minHeight: 36)
                        .overlay { Capsule().strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(f.name) to \(meal.name)")
                }
            }
        }
        if usual.isEmpty, yesterday.isEmpty {
            Text("Type a food, or scan its barcode or label.").font(Theme.Typography.footnote).foregroundStyle(.secondary)
        }
    }

    private func add(_ c: FoodCandidate) {
        withAnimation(Theme.Motion.snappy) { board.log(c, applied: model.applied(c), meal: meal) }
        model.query = ""
        focused = true
    }
}

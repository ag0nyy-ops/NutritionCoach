import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// A food the entry line can log, with the amount it would log and that amount's numbers, so the result row reads like a ledger row.
struct LedgerHit: Identifiable {
    let candidate: FoodCandidate
    /// The amount typed in front of the search ("2 eggs", "150 g rice"), resolved against this food's servings.
    let applied: AppliedQuantity?
    /// What a log without a typed amount uses: last time's amount for a food you've logged, else one serving (or 100 g).
    let fallback: Portion
    var id: String { candidate.id }

    init(candidate: FoodCandidate, query: ParsedQuery?, lastPortion: Portion? = nil) {
        self.candidate = candidate
        applied = query?.quantity.flatMap { ServingResolver.apply($0, to: candidate.resolvedServing) }
        fallback = lastPortion ?? candidate.defaultPortion
    }

    var grams: Double { applied?.grams ?? fallback.grams(servingGrams: candidate.servingGrams) }
    var nutrition: Nutrition { candidate.per100g.forGrams(grams) }
    var qty: String {
        if let a = applied { return a.unit == .servings ? a.serving.amountText(a.amount) : LedgerFormat.amount(a.amount, a.unit) }
        return fallback.unit == .servings ? candidate.serving.amountText(fallback.amount) : LedgerFormat.amount(fallback.amount, fallback.unit)
    }
}

/// The last line of every meal: type to match the food database (an amount in front is understood: "2 eggs", "6 oz chicken"),
/// tap a match or press return for the top one, or scan a barcode or a label. Focused and empty, it lists the foods you log most.
struct LedgerEntryLine: View {
    let meal: Meal
    let session: LedgerSession
    let library: [FoodItem]
    let onScan: (ScanMode) -> Void

    @Environment(\.modelContext) private var context
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var hits: [LedgerHit] = []
    @State private var network = NetworkState.localOnly
    @State private var searched = false
    /// The name of what was just logged, for the inline LOGGED stamp.
    @State private var logged: String?
    @State private var loggedCount = 0
    @ScaledMetric(relativeTo: .footnote) private var k: CGFloat = 1

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var recents: [LedgerHit] {
        library.filter { $0.useCount > 0 }.prefix(6).map {
            LedgerHit(candidate: FoodRepository.candidate($0), query: nil, lastPortion: FoodRepository.defaultPortion($0))
        }
    }
    private var shown: [LedgerHit] { trimmed.isEmpty ? (focused ? recents : []) : hits }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("+").font(LedgerTheme.mono(.body, .semibold)).foregroundStyle(focused ? LedgerTheme.fg : LedgerTheme.muted)
                    .frame(width: 24 * k - 8, alignment: .leading)
                TextField("", text: $text, prompt: Text("Log \(meal.rawValue): 2 eggs, 150 g rice").foregroundStyle(LedgerTheme.placeholder))
                    .font(LedgerTheme.mono(.footnote))
                    .foregroundStyle(LedgerTheme.fg)
                    .focused($focused)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .frame(minHeight: 44)
                    .onSubmit { if let first = hits.first, !trimmed.isEmpty { log(first) } }
                    .accessibilityLabel("Log a food to \(meal.rawValue)")
                if focused && !trimmed.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 32, height: 44) }
                        .foregroundStyle(LedgerTheme.muted).accessibilityLabel("Clear")
                }
                scanButton("barcode.viewfinder", "Scan a barcode") { onScan(.barcode) }
                scanButton("text.viewfinder", "Scan a nutrition label") { onScan(.label) }
            }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 2)
            .overlay(alignment: .bottom) { if focused { Rectangle().fill(LedgerTheme.fg).frame(height: 1) } }

            if let logged {
                HStack(spacing: 10) {
                    LedgerStamp(text: "Logged")
                    Text(logged).font(LedgerTheme.mono(.caption)).foregroundStyle(LedgerTheme.muted).lineLimit(1)
                    Spacer()
                }
                .padding(.leading, 16 + 24 * k).padding(.vertical, 8)
                .transition(.opacity)
            }

            if focused || !trimmed.isEmpty { results }
        }
        .background(focused ? LedgerTheme.panel : LedgerTheme.bg)
        .animation(.snappy(duration: 0.2), value: focused)
        .animation(.snappy(duration: 0.2), value: logged)
        .sensoryFeedback(.success, trigger: loggedCount)
        .onChange(of: text) { _, _ in session.touch() }
        .onChange(of: focused) { _, f in if f { session.touch() } }
        .task(id: trimmed) { await search() }
        .task(id: loggedCount) {
            guard loggedCount > 0 else { return }
            try? await Task.sleep(for: .seconds(2.5))
            logged = nil
        }
    }

    // MARK: results

    @ViewBuilder private var results: some View {
        let list = shown
        VStack(spacing: 0) {
            HStack {
                LedgerLabel(text: trimmed.isEmpty ? "Most logged" : "Matches", marker: true)
                Spacer()
                if !trimmed.isEmpty { networkStamp }
            }
            .padding(.leading, 16 + 24 * k).padding(.trailing, 16).padding(.vertical, 6)
            if list.isEmpty {
                Text(trimmed.isEmpty ? "Nothing logged yet. Type a food above." : (searched && network != .loading ? "No match. Try fewer words, or scan it." : "Searching…"))
                    .font(.footnote).foregroundStyle(LedgerTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 16 + 24 * k).padding(.bottom, 10)
            }
            ForEach(list) { h in
                Button { log(h) } label: { hitRow(h) }.buttonStyle(.plain)
            }
        }
    }

    private func hitRow(_ h: LedgerHit) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(h.candidate.name).font(LedgerTheme.mono(.footnote)).foregroundStyle(LedgerTheme.fg).lineLimit(1)
                Text(source(h.candidate)).font(.caption2).foregroundStyle(LedgerTheme.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(h.qty)
                .font(LedgerTheme.mono(.caption)).foregroundStyle(LedgerTheme.muted)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: LedgerTheme.qtyWidth * k, alignment: .trailing)
            LedgerNumbers(n: h.nutrition, dim: true)
        }
        .padding(.leading, 16 + 24 * k).padding(.trailing, 16).padding(.vertical, 8)
        .frame(minHeight: 44)
        .overlay(alignment: .top) { LedgerRule(dashed: true) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Logs \(h.qty) to \(meal.rawValue)")
    }

    private func source(_ c: FoodCandidate) -> String {
        let kind: String
        if c.localID != nil, c.useCount > 0 { kind = "LOGGED \(c.useCount)×" }
        else {
            switch c.resolvedKind {
            case .yours: kind = "CUSTOM"
            case .restaurant: kind = "RESTAURANT"
            case .openFoodFacts, .branded: kind = "PACKAGED"
            case .foundation, .srLegacy, .fndds: kind = "DATABASE"
            }
        }
        return c.brand.isEmpty ? kind : "\(kind) · \(c.brand)"
    }

    @ViewBuilder private var networkStamp: some View {
        switch network {
        case .loading: LedgerStamp(text: "Searching", kind: .dashed)
        case .offline: LedgerStamp(text: "Offline", kind: .inverted)
        case .online: LedgerStamp(text: "Online")
        case .localOnly: LedgerStamp(text: "On device")
        }
    }

    private func scanButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: { session.touch(); action() }) {
            Image(systemName: symbol).font(.body).frame(width: 40, height: 40)
                .overlay(Rectangle().strokeBorder(LedgerTheme.lineStrong, lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(LedgerTheme.fg)
        .accessibilityLabel(label)
    }

    // MARK: search and log

    private func search() async {
        let q = trimmed
        guard !q.isEmpty else { hits = []; searched = false; network = .localOnly; return }
        searched = false
        let lib = library.map { FoodRepository.candidate($0) }
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let hub = FoodSearchHub.shared
        let engine = await hub.engine
        let stream = await hub.results(for: q, library: lib)
        for await r in stream {
            guard !Task.isCancelled else { return }
            var list: [LedgerHit] = []
            var seen = Set<String>()
            let foods = (r.barcodeHit.map { [$0] } ?? []) + r.ranked.prefix(8).compactMap { engine.food(for: $0) }
            for c in foods where seen.insert(c.id).inserted {
                let last = c.localID.flatMap { byID[$0] }.map { FoodRepository.defaultPortion($0) }
                list.append(LedgerHit(candidate: c, query: r.query, lastPortion: last))
                if list.count == 6 { break }
            }
            hits = list
            network = r.network
            searched = true
        }
    }

    private func log(_ h: LedgerHit) {
        let day = session.dayForLogging()                      // a log left open overnight writes to today
        let item = FoodRepository.upsert(h.candidate, context: context)
        if let a = h.applied {
            FoodRepository.log(item, quantity: a, meal: meal, day: day, context: context)
        } else {
            FoodRepository.logAgain(item, meal: meal, day: day, context: context)
        }
        logged = "\(h.qty) \(item.name)"
        loggedCount += 1
        text = ""                                              // focus stays, so the next food can be typed right away
    }
}

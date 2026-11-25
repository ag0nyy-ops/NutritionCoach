import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Food log design 5: the dossier ledger.
///
/// The day reads like a page of a case file: one dense grid (item, qty, kcal, P, C, F) in monospace, a numbered section per meal with
/// its own running subtotal, and a pinned footer with the day's total, target and what's left. Quantities are edited right in the row
/// (type a number, step it, switch g / oz / servings); removing a row voids it inline with a few seconds to restore it. Every meal ends
/// in an entry line: type "2 eggs" or "150 g rice" and it matches the food database as you type, or scan a barcode or a label.
///
/// The log goes back to today after 30 idle minutes or when the date changes (`LedgerSession` / `LedgerDayClock`), so nothing you log
/// after leaving it open overnight lands on yesterday.
///
/// Needs `AppRouter` in the environment (the scanner uses it) and a model container, like the rest of the app.
struct FoodLogDesign5Ledger: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @State private var session = LedgerSession()
    @State private var scan: LedgerScanRequest?

    var body: some View {
        LedgerSheet(day: session.day, session: session, scan: $scan)
            .id(session.day)                                            // a new day gets a fresh query
            .safeAreaInset(edge: .top, spacing: 0) { LedgerDayBar(session: session) }
            .background(LedgerTheme.bg.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .tint(LedgerTheme.fg)
            .onChange(of: scenePhase) { _, phase in session.scenePhaseChanged(to: phase) }
            .onChange(of: session.day, initial: true) { _, day in router.logDay = day }      // Search adds to the day shown here
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    session.tick()
                }
            }
            .fullScreenCover(item: $scan) { r in
                ScannerView(mode: r.mode, meal: r.meal, day: r.day).environment(router)
            }
    }
}

struct LedgerScanRequest: Identifiable {
    let id = UUID()
    let mode: ScanMode
    let meal: Meal
    let day: Date
}

// MARK: the page

/// The ledger for one day.
struct LedgerSheet: View {
    let day: Date
    let session: LedgerSession
    @Binding var scan: LedgerScanRequest?

    @Environment(\.modelContext) private var context
    @Query private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @Query(sort: \FoodItem.useCount, order: .reverse) private var library: [FoodItem]
    @State private var editing: UUID?
    /// Rows voided but not deleted yet (restorable for a few seconds), by entry id.
    @State private var voided: [UUID: LogEntry] = [:]

    init(day: Date, session: LedgerSession, scan: Binding<LedgerScanRequest?>) {
        self.day = day; self.session = session; _scan = scan
        let d = day
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == d }, sort: \LogEntry.timestamp)
    }

    private var live: [LogEntry] { entries.filter { voided[$0.id] == nil } }
    private func rows(_ meal: Meal) -> [LogEntry] { entries.filter { $0.meal == meal } }
    private func total(_ list: [LogEntry]) -> Nutrition { list.reduce(Nutrition()) { $0 + $1.nutrition } }

    private var target: DailyTarget? {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        return targets.last { $0.effectiveFrom < end }
    }

    var body: some View {
        List {
            if let notice = session.notice {
                LedgerNotice(text: notice) { session.notice = nil }.ledgerRow()
            }
            ForEach(Array(Meal.allCases.enumerated()), id: \.element) { i, meal in
                Section {
                    ForEach(Array(rows(meal).enumerated()), id: \.element.id) { n, e in
                        LedgerEntryRow(entry: e, number: n + 1, isEditing: editing == e.id, isVoided: voided[e.id] != nil,
                                       onTap: { toggleEdit(e) }, onChange: { unit, amount in apply(e, unit: unit, amount: amount) },
                                       onVoid: { void(e) }, onRestore: { voided[e.id] = nil; session.touch() })
                            .ledgerRow()
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if voided[e.id] == nil { Button("Void") { void(e) }.tint(LedgerTheme.fg) }
                            }
                    }
                    LedgerEntryLine(meal: meal, session: session, library: library) { mode in
                        scan = LedgerScanRequest(mode: mode, meal: meal, day: session.dayForLogging())
                    }
                    .ledgerRow()
                } header: {
                    LedgerMealHeader(number: i + 1, meal: meal, count: rows(meal).filter { voided[$0.id] == nil }.count,
                                     total: total(rows(meal).filter { voided[$0.id] == nil }))
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) { LedgerColumnHeader() }
        .safeAreaInset(edge: .bottom, spacing: 0) { LedgerFooter(total: total(live), target: target) }
        .onChange(of: editing) { old, _ in if let old, let e = entries.first(where: { $0.id == old }) { persist(e) } }
        .onDisappear {
            if let id = editing, let e = entries.first(where: { $0.id == id }) { persist(e) }
            commitVoids()
        }
    }

    // MARK: editing

    private func toggleEdit(_ e: LogEntry) {
        session.touch()
        guard voided[e.id] == nil, e.food != nil, !e.isImported else { return }
        withAnimation(.snappy(duration: 0.22)) { editing = editing == e.id ? nil : e.id }
    }

    /// Live change while the row is open; saved (and sent to Health) once when the row closes.
    private func apply(_ e: LogEntry, unit: PortionUnit, amount: Double) {
        session.touch()
        guard let f = e.food, amount > 0, amount.isFinite else { return }
        e.unit = unit; e.amount = amount
        e.grams = Portion(unit, amount).grams(servingGrams: f.servingGrams)
        e.servings = unit == .servings ? amount : nil
    }

    private func persist(_ e: LogEntry) {
        if let f = e.food { f.lastAmount = e.amount; f.lastUnit = e.unit }
        try? context.save()
        FoodRepository.syncToHealth(e)
    }

    // MARK: voiding

    private func void(_ e: LogEntry) {
        session.touch()
        if editing == e.id { editing = nil }
        voided[e.id] = e
        let id = e.id
        Task {
            try? await Task.sleep(for: .seconds(5))
            commitVoid(id)
        }
    }

    private func commitVoid(_ id: UUID) {
        guard let e = voided.removeValue(forKey: id) else { return }       // restored in the meantime
        FoodRepository.removeFromHealth(e)
        context.delete(e)
        try? context.save()
    }

    private func commitVoids() { for id in Array(voided.keys) { commitVoid(id) } }
}

extension View {
    /// A ledger row: edge to edge, no system separators, the page's own background.
    func ledgerRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(LedgerTheme.bg)
    }
}

// MARK: preview

#if DEBUG
#Preview("Ledger") {
    let container = try! ModelContainer(for: Schema(NutritionSchema.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    LedgerPreviewData.seed(container.mainContext)
    return FoodLogDesign5Ledger()
        .modelContainer(container)
        .environment(AppRouter())
}

/// Generic sample foods for the preview (nothing personal).
@MainActor enum LedgerPreviewData {
    static func seed(_ context: ModelContext) {
        func food(_ name: String, _ kcal: Double, _ p: Double, _ c: Double, _ f: Double, serving: Double, label: String) -> FoodItem {
            let item = FoodItem(name: name, per100g: Nutrition(kcal: kcal, protein: p, carbs: c, fat: f), servingGrams: serving, servingLabel: label)
            context.insert(item)
            return item
        }
        let eggs = food("Egg, whole", 143, 12.6, 0.7, 9.5, serving: 50, label: "1 large (50 g)")
        let oats = food("Oats, rolled", 379, 13.2, 67.7, 6.5, serving: 40, label: "1/2 cup (40 g)")
        let chicken = food("Chicken breast, cooked", 165, 31, 0, 3.6, serving: 85, label: "3 oz (85 g)")
        let rice = food("White rice, cooked", 130, 2.7, 28.2, 0.3, serving: 158, label: "1 cup (158 g)")
        let yogurt = food("Greek yogurt, plain nonfat", 59, 10.3, 3.6, 0.4, serving: 170, label: "1 container (170 g)")
        FoodRepository.log(food: eggs, grams: 100, servings: 2, unit: .servings, amount: 2, meal: .breakfast, context: context)
        FoodRepository.log(food: oats, grams: 40, servings: 1, unit: .servings, amount: 1, meal: .breakfast, context: context)
        FoodRepository.log(food: chicken, grams: 170, unit: .grams, amount: 170, meal: .lunch, context: context)
        FoodRepository.log(food: rice, grams: 158, servings: 1, unit: .servings, amount: 1, meal: .lunch, context: context)
        FoodRepository.log(food: yogurt, grams: 170, servings: 1, unit: .servings, amount: 1, meal: .snacks, context: context)
        context.insert(DailyTarget(effectiveFrom: Calendar.current.startOfDay(for: .now), kcal: 2400, protein: 180, carbs: 260, fat: 70))
        try? context.save()
    }
}
#endif

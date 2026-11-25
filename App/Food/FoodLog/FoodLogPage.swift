import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic
import HealthDesign

/// One day of the Food tab, top to bottom: what's left, foods that fit it (and the search to add anything else), then the day as a feed.
struct FoodLogPage: View {
    let day: Date
    @Binding var mealOverride: Meal?
    let reset: FoodLogReset?
    let freshCount: Int
    let actions: FoodLogActions

    @Environment(AppRouter.self) var router
    @Environment(\.modelContext) var context
    @Environment(\.dynamicTypeSize) var typeSize
    @Environment(\.healthAccent) var accent
    @Environment(\.scenePhase) private var scenePhase
    @Query var entries: [LogEntry]
    @Query private var statuses: [DayStatus]
    @Query(sort: \DailyTarget.effectiveFrom) var targets: [DailyTarget]
    @Query(sort: \FoodItem.name) var library: [FoodItem]
    private var importModel = HealthImportModel.shared

    @State var search = FoodSearchModel()
    @FocusState var searchFocused: Bool
    /// What a + on this page logged (key -> log entry id), so the same + shows a check and a second tap takes it back off.
    @State var logged: [String: UUID] = [:]
    @State var logCount = 0
    @State var undo: FoodLogUndo?
    /// Swiped away but still undoable: hidden from the page now, deleted for real when the Undo bar goes.
    @State var pendingRemoval: LogEntry?
    @State var showAllFits = false
    @AppStorage("foodLog.swipeHintSeen") var swipeHintSeen = false

    init(day: Date, mealOverride: Binding<Meal?>, reset: FoodLogReset?, freshCount: Int, actions: FoodLogActions) {
        self.day = day; _mealOverride = mealOverride; self.reset = reset; self.freshCount = freshCount; self.actions = actions
        let d = day
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == d }, sort: \LogEntry.timestamp)
        _statuses = Query(filter: #Predicate<DayStatus> { $0.day == d })
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                AggressiveBannerHost().foodLogBareRow()
                if importModel.isRunning { importRow.foodLogCardRow() }
                if let reset { resetBanner(reset).foodLogCardRow() }
                FoodLogBudgetPanel(budget: budget, isToday: isToday, onOpenPlan: { router.tab = .plan })
                    .accessibilityIdentifier("foodlog.budget")
                    .foodLogCardRow()
                fitsCard
                    .id(FoodLogPage.fitsID)
                    .foodLogCardRow()
                feedHeader.foodLogCardRow()
                ForEach(Array(feed.enumerated()), id: \.element.id) { i, item in feedRow(item, first: i == 0).foodLogBareRow() }
                footer.foodLogBareRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .healthPage()
            .environment(\.defaultMinListRowHeight, 0)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: searchFocused) { _, focused in
                if focused { withAnimation(Theme.Motion.snappy) { proxy.scrollTo(FoodLogPage.fitsID, anchor: .top) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let undo {
                FoodLogUndoBar(undo: undo, onUndo: performUndo)
                    .padding(.horizontal, Theme.Spacing.screenMargin)
                    .padding(.bottom, Theme.Spacing.xs)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.snappy, value: undo)
        .loggedFeedback(trigger: logCount)
        .task(id: search.query) { await search.fetch(library: localCandidates, perGroup: 6) }
        .task(id: undo?.id) {
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { expireUndo() }
        }
        .onChange(of: search.query) { _, _ in actions.touch() }
        .onChange(of: freshCount) { _, _ in
            // the log went stale and started over: drop what was half typed
            search.query = ""; searchFocused = false; logged = [:]; showAllFits = false
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            if case .removed? = undo?.kind { undo = nil }           // leaving the app makes a delete final
            commitRemoval()
        }
        .onDisappear { commitRemoval() }
    }

    static let fitsID = "foodlog.fits"

    // MARK: what the page shows

    /// The day's entries, minus one waiting to be deleted.
    var shown: [LogEntry] { entries.filter { $0.id != pendingRemoval?.id } }

    var isToday: Bool { Calendar.current.isDateInToday(day) }

    var localCandidates: [FoodCandidate] { library.map(FoodRepository.candidate) }

    var budget: MacroBudget {
        let t = targets.current(on: day)
        return MacroBudget(target: t.map { Nutrition(kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat) }, eaten: shown.totals)
    }

    /// The meal a new entry goes to: the one picked, else the time of day (today) or the day's last meal (a past day).
    var meal: Meal { logMeal(for: day) }

    func logMeal(for target: Date) -> Meal {
        if let mealOverride { return mealOverride }
        let last = Calendar.current.isDate(target, inSameDayAs: day) ? shown.last?.meal : nil
        return FoodLogMeal.suggested(for: target, lastLogged: last)
    }

    private var importRow: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Label("Importing your Apple Health nutrition history…", systemImage: "heart.text.square")
                .font(Theme.Typography.detail.weight(.semibold))
                .symbolEffect(.pulse, isActive: importModel.isRunning)
            ProgressView(value: importModel.progress).tint(.pink)
            Text("\(importModel.imported) entries so far. You can keep using the app.")
                .font(Theme.Typography.footnote).foregroundStyle(.secondary)
        }
        .healthCard()
    }

    private func resetBanner(_ r: FoodLogReset) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.sm) {
            Image(systemName: r.reason == .newDay ? "sunrise.fill" : "clock.arrow.circlepath")
                .foregroundStyle(accent.color).padding(.top, Theme.Spacing.hairline)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(r.reason == .newDay ? "New day, so you're on today." : "You were away a while, so you're back on today.")
                    .font(Theme.Typography.detail.weight(.semibold))
                Button("Back to \(FoodLogDay.title(r.from))") { actions.undoReset() }
                    .font(Theme.Typography.detail.weight(.semibold))
                    .buttonStyle(.borderless)
                    .frame(minHeight: Theme.Spacing.rowMinHeight)
            }
            Spacer(minLength: 0)
            Button { actions.dismissReset() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold))
                    .frame(width: Theme.Spacing.rowMinHeight, height: Theme.Spacing.rowMinHeight).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Dismiss")
        }
        .healthCard()
    }

    @ViewBuilder private var footer: some View {
        let isComplete = statuses.first?.isComplete ?? false
        let kcal = shown.totals.kcal
        if !shown.isEmpty {
            VStack(spacing: Theme.Spacing.xs) {
                Button {
                    FoodRepository.setComplete(!isComplete, day: day, context: context)
                    actions.touch()
                } label: {
                    Label(isComplete ? "Day marked complete" : "Mark day complete",
                          systemImage: isComplete ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.healthSecondary)
                .sensoryFeedback(.selection, trigger: isComplete)
                .accessibilityIdentifier("foodlog.complete")
                Group {
                    if isComplete, kcal < Completeness.floorMarked || kcal > Completeness.ceiling {
                        Label("This day has \(kcal < Completeness.floorMarked ? "under 500" : "over 8,000") kcal, so it won't count toward your expenditure.",
                              systemImage: "info.circle")
                    } else if !isComplete {
                        Text("Mark a day complete when you've logged everything. Only complete days count toward your expenditure.")
                    }
                }
                .font(Theme.Typography.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.screenMargin)
            .padding(.top, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
            .animation(Theme.Motion.snappy, value: isComplete)
        } else {
            Color.clear.frame(height: Theme.Spacing.xxl)
        }
    }

    // MARK: logging

    /// Every new entry ends here: a check on the + that logged it, the logged haptic, and the Undo bar.
    func added(_ e: LogEntry, key: String?) {
        commitRemoval()
        if let key { logged[key] = e.id }
        logCount += 1
        undo = FoodLogUndo(kind: .added(e.id), title: "Added \(e.displayName)", detail: "\(NumFmt.grouped(e.nutrition.kcal)) kcal to \(e.meal.name)")
        actions.touch()
    }

    /// True while what this key logged is still on the day.
    func isLogged(_ key: String) -> Bool {
        guard let id = logged[key] else { return false }
        return shown.contains { $0.id == id }
    }

    /// One tap on a food you've logged before: same amount as last time. Tap again to take it back off.
    func relog(_ f: FoodItem) {
        let key = "food:\(f.id.uuidString)"
        if isLogged(key), let id = logged[key] { unlog(id); return }
        let d = actions.prepareToLog()
        added(FoodRepository.logAgain(f, meal: logMeal(for: d), day: d, context: context), key: key)
    }

    /// A search result's +: the amount typed in front of it ("2 eggs"), else last time's amount or one serving.
    func log(_ c: FoodCandidate) {
        let key = "c:\(c.dedupeKey)"
        if isLogged(key), let id = logged[key] { unlog(id); return }
        let d = actions.prepareToLog(), m = logMeal(for: d)
        let item = FoodRepository.upsert(c, context: context)
        let e = search.applied(c).map { FoodRepository.log(item, quantity: $0, meal: m, day: d, context: context) }
            ?? FoodRepository.logAgain(item, meal: m, day: d, context: context)
        added(e, key: key)
        search.query = ""
        searchFocused = false
    }

    /// Takes back something this page just logged: it never happened, so the food's use count goes back down too.
    func unlog(_ id: UUID) {
        if let e = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.id == id })))?.first {
            if let f = e.food { f.useCount = max(0, f.useCount - 1) }
            FoodRepository.removeFromHealth(e)
            context.delete(e)
            try? context.save()
        }
        for (k, v) in logged where v == id { logged[k] = nil }
        if case .added(let undoID)? = undo?.kind, undoID == id { undo = nil }
        actions.touch()
    }

    /// The same food and amount again, logged now.
    func again(_ e: LogEntry) {
        swipeHintSeen = true
        let d = actions.prepareToLog()
        let m = Calendar.current.isDateInToday(d) ? (mealOverride ?? FoodRepository.defaultMeal()) : e.meal
        if let f = e.food {
            added(FoodRepository.log(food: f, grams: e.grams, servings: e.servings, prep: e.prep, unit: e.unit, amount: e.amount,
                                     meal: m, day: d, context: context), key: nil)
        } else if let q = e.quickAdd {
            added(FoodRepository.quickAdd(q, meal: m, day: d, context: context), key: nil)
        }
    }

    func canRepeat(_ e: LogEntry) -> Bool { e.food != nil || (e.quickAdd != nil && !e.isImported) }

    func move(_ e: LogEntry, to m: Meal) {
        e.meal = m
        try? context.save()
        actions.touch()
    }

    /// No "are you sure": it goes at once, and the Undo bar brings it back.
    func remove(_ e: LogEntry) {
        swipeHintSeen = true
        commitRemoval()
        withAnimation(Theme.Motion.snappy) { pendingRemoval = e }
        undo = FoodLogUndo(kind: .removed(e.id), title: "Removed \(e.displayName)", detail: "\(NumFmt.grouped(e.nutrition.kcal)) kcal")
        actions.touch()
    }

    /// Deletes the entry waiting behind the Undo bar for real.
    func commitRemoval() {
        guard let e = pendingRemoval else { return }
        pendingRemoval = nil
        FoodRepository.removeFromHealth(e)
        context.delete(e)
        try? context.save()
    }

    func performUndo() {
        guard let u = undo else { return }
        switch u.kind {
        case .added(let id): unlog(id)
        case .removed: withAnimation(Theme.Motion.snappy) { pendingRemoval = nil }
        }
        undo = nil
        actions.touch()
    }

    private func expireUndo() {
        if case .removed? = undo?.kind { commitRemoval() }
        undo = nil
    }

    // MARK: opening

    func open(_ e: LogEntry) {
        if e.food == nil { actions.open(.quickEdit(e)) } else { actions.open(.detail(FoodDetailTarget(entry: e))) }
    }

    func openDetail(_ f: FoodItem) {
        let d = actions.prepareToLog()
        actions.open(.detail(FoodDetailTarget(candidate: FoodRepository.candidate(f), meal: logMeal(for: d), day: d, fromSearch: true,
                                              lastPortion: f.lastAmount > 0 ? Portion(f.lastUnit, f.lastAmount) : nil,
                                              lastPrep: f.lastAmount > 0 && f.lastPrep != .none ? f.lastPrep : FoodRepository.defaultPrep(f))))
    }

    func openDetail(_ c: FoodCandidate) {
        let lib = c.localID.flatMap { id in library.first { $0.id == id } }
        let d = actions.prepareToLog()
        actions.open(.detail(FoodDetailTarget(candidate: c, meal: logMeal(for: d), day: d, fromSearch: true,
                                              lastPortion: lib.flatMap { $0.lastAmount > 0 ? Portion($0.lastUnit, $0.lastAmount) : nil },
                                              lastPrep: lib.flatMap { $0.lastAmount > 0 && $0.lastPrep != .none ? $0.lastPrep : FoodRepository.defaultPrep($0) },
                                              applied: search.applied(c))))
    }
}

extension View {
    /// A card on the page: the screen margins, half the card gap above and below, no separator or row background.
    func foodLogCardRow() -> some View {
        listRowInsets(EdgeInsets(top: Theme.Spacing.cardGap / 2, leading: Theme.Spacing.screenMargin,
                                 bottom: Theme.Spacing.cardGap / 2, trailing: Theme.Spacing.screenMargin))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// A row that draws its own margins (the feed and its rail).
    func foodLogBareRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

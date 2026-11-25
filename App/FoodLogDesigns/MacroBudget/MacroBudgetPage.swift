import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import MacroBudgetLogic

/// One day of design 4: budget, what fits it, adding, and the day's entries (in that order, top to bottom).
struct MacroBudgetPage: View {
    let day: Date
    @Binding var meal: Meal
    let reset: MB4Reset?
    let actions: MB4Actions

    @Environment(AppRouter.self) var router
    @Environment(\.modelContext) var context
    @Environment(\.dynamicTypeSize) var typeSize
    @Query var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) var targets: [DailyTarget]
    @Query(sort: \FoodItem.name) var library: [FoodItem]

    @State var search = FoodSearchModel()
    @FocusState var searchFocused: Bool
    /// What a tap logged in this visit, so tapping the same food again takes it back off (key -> log entry id).
    @State var logged: [String: UUID] = [:]
    @State var logCount = 0
    @State var showEntries = false
    @State var confirmRemove: UUID?

    init(day: Date, meal: Binding<Meal>, reset: MB4Reset?, actions: MB4Actions) {
        self.day = day; _meal = meal; self.reset = reset; self.actions = actions
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == day }, sort: \LogEntry.timestamp)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    dayHeader
                    if let reset { resetBanner(reset) }
                    MacroBudgetPanel(budget: budget, isToday: isToday, onOpenPlan: { router.tab = .plan })
                        .accessibilityIdentifier("mb4.budget")
                    if !searching { suggestionsCard }
                    addCard.id("mb4.add")
                    entriesCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background(Color.page)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: searchFocused) { _, focused in
                if focused { withAnimation(.snappy) { proxy.scrollTo("mb4.add", anchor: .top) } }
            }
        }
        .navigationTitle("Food")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Log", systemImage: "plus") { actions.moreWays() }.primaryToolbarAction()
            }
        }
        .sensoryFeedback(.success, trigger: logCount)
        .task(id: search.query) { await search.fetch(library: localCandidates, perGroup: 6) }
        .onChange(of: search.query) { _, _ in actions.touch() }
    }

    // MARK: budget

    var localCandidates: [FoodCandidate] { library.map(FoodRepository.candidate) }

    var isToday: Bool { Calendar.current.isDateInToday(day) }

    var budget: MacroBudget {
        let t = targets.current(on: day)
        return MacroBudget(target: t.map { Nutrition(kcal: $0.kcal, protein: $0.protein, carbs: $0.carbs, fat: $0.fat) }, eaten: entries.totals)
    }

    // MARK: header

    private var dayHeader: some View {
        HStack(spacing: 4) {
            Button { actions.step(-1) } label: {
                Image(systemName: "chevron.left").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Previous day")
            Spacer(minLength: 0)
            Button { if !isToday { actions.goToday() } } label: {
                VStack(spacing: 0) {
                    Text(MB4Day.title(day)).font(.headline)
                    if !isToday { Text("Tap for today").font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(isToday ? "" : "Goes back to today")
            Spacer(minLength: 0)
            Button { actions.step(1) } label: {
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(isToday)
            .accessibilityLabel("Next day")
        }
        .tint(.primary)
        .padding(.top, 4)
    }

    private func resetBanner(_ r: MB4Reset) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: r.reason == .newDay ? "sunrise" : "clock.arrow.circlepath").foregroundStyle(Color.actionGreen).padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(r.reason == .newDay ? "New day, so you're on today." : "You were away a while, so you're back on today.")
                    .font(.subheadline.weight(.semibold))
                Button("Back to \(MB4Day.title(r.from))") { actions.undoReset() }.font(.subheadline)
            }
            Spacer(minLength: 0)
            Button { actions.dismissReset() } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 32, height: 32) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Dismiss")
        }
        .foodCard(padding: 14)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: logging

    /// One tap on a food you've logged before: same amount as last time. Tap again to take it back off.
    func relog(_ f: FoodItem) {
        let key = "food:\(f.id.uuidString)"
        if let id = logged[key] { unlog(id, key: key); return }
        let d = actions.prepareToLog()
        let e = FoodRepository.logAgain(f, meal: meal, day: d, context: context)
        logged[key] = e.id; logCount += 1
    }

    /// A search result's +: the amount typed in front of it ("2 eggs"), else last time's amount or one serving.
    func log(_ c: FoodCandidate) {
        let key = "c:\(c.dedupeKey)"
        if let id = logged[key] { unlog(id, key: key); return }
        let d = actions.prepareToLog()
        let item = FoodRepository.upsert(c, context: context)
        let e = search.applied(c).map { FoodRepository.log(item, quantity: $0, meal: meal, day: d, context: context) }
            ?? FoodRepository.logAgain(item, meal: meal, day: d, context: context)
        logged[key] = e.id; logCount += 1
    }

    func unlog(_ id: UUID, key: String) {
        if let e = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.id == id })))?.first {
            if let f = e.food { f.useCount = max(0, f.useCount - 1) }
            FoodRepository.removeFromHealth(e)
            context.delete(e); try? context.save()
        }
        logged[key] = nil
        actions.touch()
    }

    func remove(_ e: LogEntry) {
        FoodRepository.removeFromHealth(e)
        context.delete(e); try? context.save()
        confirmRemove = nil
        actions.touch()
    }

    func openDetail(_ f: FoodItem) {
        let d = actions.prepareToLog()
        actions.open(.detail(FoodDetailTarget(candidate: FoodRepository.candidate(f), meal: meal, day: d, fromSearch: true,
                                              lastPortion: f.lastAmount > 0 ? Portion(f.lastUnit, f.lastAmount) : nil,
                                              lastPrep: f.lastAmount > 0 && f.lastPrep != .none ? f.lastPrep : FoodRepository.defaultPrep(f))))
    }

    func openDetail(_ c: FoodCandidate) {
        let lib = c.localID.flatMap { id in library.first { $0.id == id } }
        let d = actions.prepareToLog()
        actions.open(.detail(FoodDetailTarget(candidate: c, meal: meal, day: d, fromSearch: true,
                                              lastPortion: lib.flatMap { $0.lastAmount > 0 ? Portion($0.lastUnit, $0.lastAmount) : nil },
                                              lastPrep: lib.flatMap { $0.lastAmount > 0 && $0.lastPrep != .none ? $0.lastPrep : FoodRepository.defaultPrep($0) },
                                              applied: search.applied(c))))
    }
}

enum MB4Day {
    static func title(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// Small helpers for showing what a food costs against the budget.
enum MB4Text {
    /// "leaves 820" / "fills it" / "140 over", in calories.
    static func leaves(_ kcalLeftAfter: Double) -> String {
        let v = kcalLeftAfter.rounded()
        if v > 0 { return "leaves \(NumFmt.grouped(v))" }
        if v == 0 { return "fills it" }
        return "\(NumFmt.grouped(-v)) over"
    }

    /// The nutrition a one-tap re-log of this food adds: last time's amount and raw/cooked, else one serving.
    @MainActor static func relogNutrition(_ f: FoodItem) -> Nutrition {
        let p = FoodRepository.defaultPortion(f)
        let prep = f.lastAmount > 0 && f.lastPrep != .none ? f.lastPrep : FoodRepository.defaultPrep(f)
        return f.per100g(as: f.canSwitchPrep ? prep : .none).forGrams(p.grams(servingGrams: f.servingGrams))
    }
}

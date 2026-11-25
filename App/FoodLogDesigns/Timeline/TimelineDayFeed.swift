import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// One day of the timeline: the pinned summary, the feed, and the composer at its end.
struct TimelineDayFeed: View {
    let day: Date
    let session: TimelineLogSession

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(\.healthAccent) private var accent
    @Query private var entries: [LogEntry]
    @Query private var statuses: [DayStatus]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @Query private var foods: [FoodItem]

    @State private var search = FoodSearchModel()
    /// The meal picked on the composer; nil = the one the time of day suggests.
    @State private var mealOverride: Meal?
    /// The last food logged from here, for the inline "Added · Undo".
    @State private var lastAdded: LogEntry?
    @State private var logPulse = 0
    @State private var editing: FoodDetailTarget?
    @State private var editingQuick: LogEntry?
    @State private var scanner: ScanMode?

    init(day: Date, session: TimelineLogSession) {
        self.day = day
        self.session = session
        let d = day
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == d }, sort: \LogEntry.timestamp)
        _statuses = Query(filter: #Predicate<DayStatus> { $0.day == d })
    }

    private var calendar: Calendar { .current }
    private var isToday: Bool { calendar.isDateInToday(day) }
    private var isComplete: Bool { statuses.first?.isComplete ?? false }
    private var items: [TimelineItem] { TimelineItem.feed(entries, isToday: isToday) }

    /// Foods you've logged before, latest first: the one-tap chips under an empty composer.
    private var recents: [FoodItem] {
        Array(foods.compactMap { f in f.lastUsed.map { (f, $0) } }.sorted { $0.1 > $1.1 }.prefix(10).map(\.0))
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                let rows = items
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    row(item, first: index == 0)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .healthPage()
            .environment(\.defaultMinListRowHeight, 0)
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                TimelineSummaryBar(eaten: entries.totals, target: targets.current(on: day))
            }
            .onChange(of: entries.count) { _, _ in
                withAnimation(Theme.Motion.snappy) { proxy.scrollTo(TimelineItem.composerID, anchor: .bottom) }
            }
            .onChange(of: session.resets) { _, _ in
                // the log went stale: start the session over on today, at the end of the feed
                search.query = ""; lastAdded = nil; mealOverride = nil
                proxy.scrollTo(TimelineItem.composerID, anchor: .bottom)
            }
        }
        .task(id: search.query) { await search.fetch(library: foods.map(FoodRepository.candidate)) }
        .task(id: lastAdded?.id) {
            guard lastAdded != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation(Theme.Motion.snappy) { lastAdded = nil } }
        }
        .onChange(of: search.query) { _, _ in session.touch(router) }
        .loggedFeedback(trigger: logPulse)
        .sheet(item: $editing) { FoodDetailView(target: $0).tallSheet() }
        .sheet(item: $editingQuick) { QuickAddSheet(meal: $0.meal, day: $0.day, editing: $0).shortSheet() }
        .fullScreenCover(item: $scanner) { ScannerView(mode: $0, meal: meal(for: router.logDay), day: router.logDay) }
    }

    // MARK: rows

    @ViewBuilder private func row(_ item: TimelineItem, first: Bool) -> some View {
        switch item {
        case .meal(let meal, let kcal, _):
            TimelineRow(rail: TimelineRail(node: .none, startsHere: first)) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Text(meal.name).font(Theme.Typography.category).foregroundStyle(Theme.Palette.calories)
                    Text("\(NumFmt.grouped(kcal)) kcal").font(Theme.Typography.unit).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.top, Theme.Spacing.xs)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        case .gap(let minutes, _):
            TimelineRow(rail: TimelineRail(node: .none, startsHere: first, dashed: true)) {
                Text("\(TimelineFormat.gap(minutes)) between")
                    .font(Theme.Typography.caption).foregroundStyle(.tertiary)
                    .padding(.vertical, Theme.Spacing.xxs)
            }
        case .entry(let e, let showTime):
            TimelineRow(time: showTime ? e.timestamp : nil, rail: TimelineRail(node: e.isImported ? .imported : .entry, startsHere: first)) {
                TimelineEntryContent(entry: e)
            }
            .onTapGesture { open(e) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(e.isImported ? "" : "Opens it to edit")
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) { delete(e) } label: { Label("Delete", systemImage: "trash") }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if canRepeat(e) {
                    Button { again(e) } label: { Label("Again", systemImage: "arrow.clockwise") }.tint(accent.color)
                }
            }
            .contextMenu { menu(for: e) }
        case .empty(let today):
            TimelineRow(rail: TimelineRail(node: .open, startsHere: first)) {
                Text(today ? "Nothing logged yet today." : "Nothing logged on this day.")
                    .font(Theme.Typography.detail).foregroundStyle(.secondary)
            }
        case .now:
            TimelineView(.everyMinute) { ctx in
                TimelineRow(time: ctx.date, timeColor: accent.color, rail: TimelineRail(node: .now, startsHere: first)) {
                    Text("Now").font(Theme.Typography.caption.weight(.semibold)).foregroundStyle(accent.color)
                }
            }
            .id("now")
        case .composer:
            TimelineRow(timeText: "", rail: TimelineRail(node: .add, startsHere: first, endsHere: true)) {
                TimelineComposer(search: search, meal: meal(for: day), mealOverride: $mealOverride, recents: recents, lastAdded: lastAdded,
                                 portion: lastPortion(for:), onLog: logCandidate(_:), onLogAgain: logAgain(_:), onDetail: detail(_:),
                                 onScan: scan(_:), onMore: more, onUndo: undo)
            }
            .id(TimelineItem.composerID)
        case .footer:
            footer
        }
    }

    @ViewBuilder private var footer: some View {
        if !entries.isEmpty {
            VStack(spacing: Theme.Spacing.xs) {
                Button {
                    FoodRepository.setComplete(!isComplete, day: day, context: context)
                    session.touch(router)
                } label: {
                    Label(isComplete ? "Day marked complete" : "Mark day complete",
                          systemImage: isComplete ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.healthSecondary)
                .accessibilityIdentifier("timeline.complete")
                if !isComplete {
                    Text("Complete days count toward your expenditure.")
                        .font(Theme.Typography.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.screenMargin)
            .padding(.top, Theme.Spacing.sm)
            .padding(.bottom, Theme.Spacing.xl)
            .animation(Theme.Motion.snappy, value: isComplete)
        } else {
            Color.clear.frame(height: Theme.Spacing.xl)
        }
    }

    @ViewBuilder private func menu(for e: LogEntry) -> some View {
        if canRepeat(e) { Button("Log again now", systemImage: "arrow.clockwise") { again(e) } }
        if !e.isImported {
            Menu("Move to", systemImage: "arrow.turn.down.right") {
                ForEach(Meal.allCases.filter { $0 != e.meal }, id: \.self) { m in
                    Button(m.name) { move(e, to: m) }
                }
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { delete(e) }
    }

    // MARK: logging

    /// The meal a new entry goes to: the one picked on the composer, else the time of day (today) or the day's last meal (a past day).
    private func meal(for target: Date) -> Meal {
        if let mealOverride { return mealOverride }
        if calendar.isDateInToday(target) { return FoodRepository.defaultMeal() }
        return entries.max { $0.timestamp < $1.timestamp }?.meal ?? .snacks
    }

    /// Every log starts here: a stale log jumps to today first, so the entry never lands on yesterday.
    private func logDay() -> Date {
        session.refresh(router)
        return router.logDay
    }

    private func added(_ e: LogEntry) {
        withAnimation(Theme.Motion.snappy) { lastAdded = e }
        search.query = ""
        logPulse += 1
    }

    private func logCandidate(_ c: FoodCandidate) {
        let d = logDay(), m = meal(for: d)
        let item = FoodRepository.upsert(c, context: context)
        let e = search.applied(c).map { FoodRepository.log(item, quantity: $0, meal: m, day: d, context: context) }
            ?? FoodRepository.logAgain(item, meal: m, day: d, context: context)
        added(e)
    }

    private func logAgain(_ f: FoodItem) {
        let d = logDay()
        added(FoodRepository.logAgain(f, meal: meal(for: d), day: d, context: context))
    }

    private func canRepeat(_ e: LogEntry) -> Bool { e.food != nil || (e.quickAdd != nil && !e.isImported) }

    /// The same food and amount again, logged now.
    private func again(_ e: LogEntry) {
        let d = logDay()
        let m = calendar.isDateInToday(d) ? FoodRepository.defaultMeal() : e.meal
        if let f = e.food {
            added(FoodRepository.log(food: f, grams: e.grams, servings: e.servings, prep: e.prep, unit: e.unit, amount: e.amount,
                                     meal: m, day: d, context: context))
        } else if let q = e.quickAdd {
            added(FoodRepository.quickAdd(q, meal: m, day: d, context: context))
        }
    }

    private func move(_ e: LogEntry, to m: Meal) {
        e.meal = m
        try? context.save()
        session.touch(router)
    }

    private func delete(_ e: LogEntry) {
        if lastAdded?.id == e.id { lastAdded = nil }
        FoodRepository.removeFromHealth(e)
        withAnimation(Theme.Motion.snappy) { context.delete(e) }
        try? context.save()
        session.touch(router)
    }

    private func undo() {
        guard let e = lastAdded else { return }
        lastAdded = nil
        delete(e)
    }

    private func open(_ e: LogEntry) {
        session.touch(router)
        if e.food != nil { editing = FoodDetailTarget(entry: e) }
        else if e.quickAdd != nil, !e.isImported { editingQuick = e }
    }

    /// A food's page, to change the amount before logging it.
    private func detail(_ c: FoodCandidate) {
        let d = logDay()
        editing = FoodDetailTarget(candidate: c, meal: meal(for: d), day: d, fromSearch: true, lastPortion: lastPortion(for: c),
                                   applied: search.applied(c), onAdded: { e in added(e) })
    }

    private func scan(_ mode: ScanMode) {
        _ = logDay()
        scanner = mode
    }

    /// Quick add, describe a meal, a photo, recipes, restaurants: the app's full Add Food sheet.
    private func more() {
        let d = logDay()
        router.presentAdd(meal: meal(for: d))
    }

    /// What you logged last time for a food in your library: the amount the + logs, so the row says it.
    private func lastPortion(for c: FoodCandidate) -> Portion? {
        guard let id = c.localID, let f = foods.first(where: { $0.id == id }), f.lastAmount > 0 else { return nil }
        return FoodRepository.defaultPortion(f)
    }
}

import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// Food log, design 2: a one-line command bar.
///
/// Keyboard first. Everything is logged from one bar pinned to the bottom: type "2 eggs and toast", "chipotle bowl 1.5",
/// "lunch: turkey sandwich" or "500 kcal 30p", and the line is split into foods that are matched against the database as you type.
/// Each match shows inline above the bar; tap it to pick another, tap the dot to leave it out, Return logs them all.
/// The barcode and label scanners sit in the bar. The day's entries are a compact list above.
///
/// The log goes back to today when it has sat idle for 30 minutes or the day has changed (`CommandBarLogDay`).
struct FoodLogDesign2CommandBar: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Query private var library: [FoodItem]

    @State private var model = CommandBarModel()
    @State private var chosenMeal = FoodRepository.defaultMeal()
    @State private var scanMode: ScanMode?
    @FocusState private var typing: Bool
    /// When the log was last used; nil until it has been shown once (so a log first opened today never starts on the day the app launched).
    @State private var lastActive: Date?
    @State private var dayNote: String?
    @State private var submitWhenSettled = false

    /// A meal named in the line wins over the chip.
    private var meal: Meal { model.mealHint ?? chosenMeal }

    var body: some View {
        NavigationStack {
            CommandBarDayList(day: router.logDay, meal: meal, model: model, onUse: touch)
                .id(router.logDay)
                .background(Color.page)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .principal) { dayPicker } }
                .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        }
        .fullScreenCover(item: $scanMode) { ScannerView(mode: $0, meal: meal, day: router.logDay).environment(router) }
        .onAppear(perform: refreshDay)
        .onDisappear { lastActive = .now }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshDay() } else { lastActive = .now }      // leaving the app counts as the last use
        }
        .onChange(of: model.text) { _, _ in refreshDay() }
        .onChange(of: model.settled) { _, settled in
            if settled, submitWhenSettled { submitWhenSettled = false; logLine() }
        }
        .task(id: model.text) { await model.refresh(library: library.map(FoodRepository.candidate)) }
        .task {
            // the screen can stay up with nobody using it: check once a minute
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if let lastActive, CommandBarLogDay.isStale(lastActive: lastActive, now: .now) { refreshDay() }
            }
        }
        .sensoryFeedback(.success, trigger: model.logCount)
    }

    // MARK: day

    private var dayPicker: some View {
        HStack(spacing: 4) {
            Button { shiftDay(-1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                .accessibilityLabel("Previous day")
            Button { router.logDay = Calendar.current.startOfDay(for: .now); touch() } label: {
                Text(Self.dayTitle(router.logDay)).font(.headline).frame(minWidth: 110)
            }
            .tint(.primary)
            .accessibilityHint("Goes back to today")
            Button { shiftDay(1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                .disabled(Calendar.current.isDateInToday(router.logDay))
                .accessibilityLabel("Next day")
        }
    }

    static func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func shiftDay(_ by: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: by, to: router.logDay) else { return }
        router.logDay = Calendar.current.startOfDay(for: min(d, .now)); touch()
    }

    private func touch() { lastActive = .now }

    /// Goes back to today when the log went stale, then marks it used.
    private func refreshDay() {
        let now = Date()
        let day = CommandBarLogDay.resolve(shown: router.logDay, lastActive: lastActive, now: now)
        if day != router.logDay {
            let wasUsed = lastActive != nil
            router.logDay = day
            if wasUsed { withAnimation(.snappy) { dayNote = "Back on today, so new food goes on today." } }
        }
        lastActive = now
    }

    // MARK: bar

    private var bottom: some View {
        VStack(spacing: 8) {
            if let dayNote {
                CommandBarNote(text: dayNote, symbol: "calendar", action: nil) { withAnimation(.snappy) { self.dayNote = nil } }
                    .task { try? await Task.sleep(for: .seconds(6)); withAnimation(.snappy) { self.dayNote = nil } }
            }
            if let logged = model.lastLoggedSummary, !model.hasLine {
                CommandBarNote(text: "Logged \(logged)", symbol: "checkmark.circle.fill", action: ("Undo", { model.undoLast(context: context) })) {
                    model.dismissLogged()
                }
                .task(id: logged) { try? await Task.sleep(for: .seconds(8)); model.dismissLogged() }
            }
            if model.hasLine {
                CommandBarTray(model: model, meal: meal) { submit() }
            } else if typing {
                CommandBarRecents(foods: recents) { food in
                    refreshDay()
                    model.logAgain(food, meal: meal, day: router.logDay, context: context)
                }
            }
            bar
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.snappy, value: model.hasLine)
        .animation(.snappy, value: typing)
    }

    private var bar: some View {
        HStack(spacing: 6) {
            Button { cycleMeal() } label: {
                Text(meal.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 10).frame(height: 34)
                    .background(model.mealHint == nil ? Color.secondary.opacity(0.16) : Color.actionGreen.opacity(0.25), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Meal: \(meal.name)")
            .accessibilityHint(model.mealHint == nil ? "Switches to the next meal" : "Set by what you typed")

            TextField("2 eggs and toast", text: $model.text)
                .focused($typing)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit(submit)
                .frame(minHeight: 34)
                .accessibilityLabel("Log food")

            if model.hasLine {
                Button { model.clear() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 34, height: 34) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            } else {
                scanButton("barcode.viewfinder", "Scan a barcode", .barcode)
                scanButton("text.viewfinder", "Scan a nutrition label", .label)
            }
        }
        .padding(.leading, 6).padding(.trailing, 4).padding(.vertical, 5)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    private func scanButton(_ symbol: String, _ label: String, _ mode: ScanMode) -> some View {
        Button { refreshDay(); scanMode = mode } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 34, height: 34)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func cycleMeal() {
        let all = Meal.allCases
        chosenMeal = all[(all.firstIndex(of: meal).map { $0 + 1 } ?? 0) % all.count]
        touch()
    }

    private var recents: [FoodItem] {
        library.filter { $0.lastUsed != nil && $0.lastAmount > 0 }
            .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
            .prefix(10).map { $0 }
    }

    // MARK: logging

    private func submit() {
        guard model.hasLine else { return }
        typing = true
        if model.settled { logLine() } else { submitWhenSettled = true }        // Return before the matches landed logs them when they do
    }

    private func logLine() {
        refreshDay()                                                             // a line typed into a stale log lands on today
        model.commit(meal: meal, day: router.logDay, context: context)
        typing = true
    }
}

// MARK: the day's entries

/// The compact list above the bar: a one-line total, then each meal's entries on one line apiece. Tap an entry to adjust or remove it in place.
private struct CommandBarDayList: View {
    let day: Date
    let meal: Meal
    let model: CommandBarModel
    let onUse: () -> Void
    @Environment(\.modelContext) private var context
    @Query private var entries: [LogEntry]
    @Query(sort: \DailyTarget.effectiveFrom) private var targets: [DailyTarget]
    @State private var open: LogEntry.ID?

    init(day: Date, meal: Meal, model: CommandBarModel, onUse: @escaping () -> Void) {
        self.day = day; self.meal = meal; self.model = model; self.onUse = onUse
        _entries = Query(filter: #Predicate<LogEntry> { $0.day == day }, sort: \LogEntry.timestamp)
    }

    var body: some View {
        List {
            Section { totalsLine.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16)) }
            if entries.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nothing logged \(Calendar.current.isDateInToday(day) ? "today" : "on this day") yet.").font(.headline)
                        Text("Type what you ate in the bar below. Try \"2 eggs and toast\", \"chipotle bowl 1.5\", \"lunch: turkey sandwich\" or \"500 kcal 30p\".")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
            ForEach(Meal.allCases, id: \.self) { m in
                let rows = entries.filter { $0.meal == m }
                if !rows.isEmpty {
                    Section {
                        ForEach(rows) { e in
                            CommandBarEntryRow(entry: e, isOpen: open == e.id,
                                               onTap: { withAnimation(.snappy) { open = open == e.id ? nil : e.id }; onUse() },
                                               onStep: { step(e, by: $0) }, onAgain: { again(e) }, onDelete: { delete(e) })
                        }
                        .onDelete { idx in for i in idx { delete(rows[i]) } }
                    } header: {
                        HStack {
                            Text(m.name)
                            Spacer()
                            Text("\(NumFmt.grouped(rows.totals.kcal)) kcal").monospacedDigit()
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var totalsLine: some View {
        let eaten = entries.totals, target = targets.current(on: day)
        return HStack(alignment: .firstTextBaseline) {
            Text(NumFmt.grouped(eaten.kcal)).font(.title3.weight(.semibold)).monospacedDigit().rolling(eaten.kcal)
            Text(target.map { "/ \(NumFmt.grouped($0.kcal)) kcal" } ?? "kcal").font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 8) {
                Text("\(NumFmt.int(eaten.protein))P").foregroundStyle(Color.protein)
                Text("\(NumFmt.int(eaten.carbs))C").foregroundStyle(Color.carbs)
                Text("\(NumFmt.int(eaten.fat))F").foregroundStyle(Color.fat)
            }
            .font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// − / + on an open entry: half a serving, 1 oz or 25 g at a time.
    private func step(_ e: LogEntry, by sign: Double) {
        guard e.food != nil, e.amount > 0 else { return }
        let perUnit = e.grams / e.amount
        let stepSize: Double = switch e.unit { case .servings: 0.5; case .ounces: 1; case .grams: 25 }
        let next = (e.amount + sign * stepSize)
        guard next > 0.001 else { return }
        e.amount = next; e.grams = next * perUnit
        e.servings = e.unit == .servings ? next : nil
        if let f = e.food { f.lastAmount = next; f.lastUnit = e.unit }
        try? context.save()
        FoodRepository.syncToHealth(e)
        onUse()
    }

    private func again(_ e: LogEntry) {
        if let f = e.food { model.logAgain(f, meal: meal, day: day, context: context) }
        else if let q = e.quickAdd { FoodRepository.quickAdd(q, meal: meal, day: day, context: context) }
        onUse()
    }

    private func delete(_ e: LogEntry) {
        FoodRepository.removeFromHealth(e)
        context.delete(e)
        try? context.save()
        if open == e.id { open = nil }
        onUse()
    }
}

private struct CommandBarEntryRow: View {
    let entry: LogEntry
    let isOpen: Bool
    let onTap: () -> Void
    let onStep: (Double) -> Void
    let onAgain: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onTap) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.displayName).oneLineUnlessLargeText()
                    if let a = entry.amountText { Text(a).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 8)
                    Text(NumFmt.grouped(entry.nutrition.kcal)).monospacedDigit().foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Closes the controls" : "Shows amount controls")

            if isOpen {
                HStack(spacing: 10) {
                    Text(NumFmt.macros(entry.nutrition)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    if entry.food != nil, !entry.isImported {
                        Button { onStep(-1) } label: { Image(systemName: "minus") }.accessibilityLabel("Less")
                        Button { onStep(1) } label: { Image(systemName: "plus") }.accessibilityLabel("More")
                    }
                    Button("Again", action: onAgain)
                    Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.accessibilityLabel("Delete")
                }
                .buttonStyle(.bordered).controlSize(.small)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

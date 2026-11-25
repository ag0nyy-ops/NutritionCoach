import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// The one inline note a plate shows after a change ("Added Eggs · Undo"). Never an alert.
struct PlatesFlash: Equatable {
    let id = UUID()
    var meal: Meal
    var text: String
    var canUndo: Bool
}

/// A scanner opened from a plate's tray.
struct PlateScan: Identifiable {
    let id = UUID()
    var mode: ScanMode
    var meal: Meal
    var day: Date
}

/// Shared state and actions for the plates on one day: which plate has its tray open, which chip is picked, drag hover, the inline note.
@MainActor @Observable final class PlatesBoard {
    var openTray: Meal?
    var selected: UUID?
    var hovering: Meal?
    var flash: PlatesFlash?
    var scan: PlateScan?

    @ObservationIgnored var context: ModelContext?
    /// Re-checks the day (30 min / new day rule) right before anything is logged, and returns the day to log into.
    @ObservationIgnored var logDay: () -> Date = { Calendar.current.startOfDay(for: .now) }
    @ObservationIgnored var touch: () -> Void = {}
    @ObservationIgnored private var undoAction: (() -> Void)?

    // MARK: trays and picking

    func toggleTray(_ meal: Meal) {
        touch()
        selected = nil
        openTray = openTray == meal ? nil : meal
    }

    func pick(_ e: LogEntry) {
        touch()
        openTray = nil
        selected = selected == e.id ? nil : e.id
    }

    func openScanner(_ mode: ScanMode, meal: Meal) {
        scan = PlateScan(mode: mode, meal: meal, day: logDay())
    }

    // MARK: logging

    /// Logs a search result: the amount typed in front of it ("2 eggs") when there is one, else what you had last time (or one serving).
    func log(_ c: FoodCandidate, applied: AppliedQuantity?, meal: Meal) {
        guard let context else { return }
        let day = logDay()
        let item = FoodRepository.upsert(c, context: context)
        let e = applied.map { FoodRepository.log(item, quantity: $0, meal: meal, day: day, context: context) }
            ?? FoodRepository.logAgain(item, meal: meal, day: day, context: context)
        added(e, meal: meal)
    }

    /// One tap on a food you usually have at this meal.
    func logAgain(_ f: FoodItem, meal: Meal) {
        guard let context else { return }
        let e = FoodRepository.logAgain(f, meal: meal, day: logDay(), context: context)
        added(e, meal: meal)
    }

    func copy(_ entries: [LogEntry], to meal: Meal) {
        guard let context, !entries.isEmpty else { return }
        let n = FoodRepository.copy(entries, to: logDay(), meal: meal, context: context)
        undoAction = nil
        flash = PlatesFlash(meal: meal, text: "Copied \(n) \(n == 1 ? "food" : "foods") from yesterday", canUndo: false)
    }

    private func added(_ e: LogEntry, meal: Meal) {
        let id = e.id
        undoAction = { [weak self] in
            guard let self, let context = self.context,
                  let hit = try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate<LogEntry> { $0.id == id })).first else { return }
            if let f = hit.food { f.useCount = max(0, f.useCount - 1) }
            FoodRepository.removeFromHealth(hit)
            context.delete(hit)
            try? context.save()
        }
        flash = PlatesFlash(meal: meal, text: "Added \(e.displayName)\(e.amountText.map { " · \($0)" } ?? "")", canUndo: true)
    }

    // MARK: changing what's on a plate

    /// A chip dropped on another plate (or moved with the editor's meal buttons).
    func move(_ e: LogEntry, to meal: Meal) {
        guard let context, e.meal != meal else { return }
        touch()
        let from = e.meal
        e.meal = meal
        try? context.save()
        FoodRepository.syncToHealth(e)
        undoAction = { [weak self] in
            e.meal = from
            try? self?.context?.save()
            FoodRepository.syncToHealth(e)
        }
        flash = PlatesFlash(meal: meal, text: "Moved \(e.displayName) to \(meal.name)", canUndo: true)
    }

    func move(id: String, to meal: Meal, among entries: [LogEntry]) -> Bool {
        guard let uuid = UUID(uuidString: id), let e = entries.first(where: { $0.id == uuid }) else { return false }
        move(e, to: meal)
        return true
    }

    /// Sets the amount (in the entry's unit, or a new unit). Grams stay the source of truth for nutrition.
    func setAmount(_ e: LogEntry, amount: Double, unit: PortionUnit) {
        guard let context, let food = e.food, amount > 0 else { return }
        touch()
        e.unit = unit
        e.amount = amount
        e.grams = Portion(unit, amount).grams(servingGrams: food.servingGrams)
        e.servings = unit == .servings ? amount : nil
        food.lastAmount = amount; food.lastUnit = unit
        try? context.save()
        FoodRepository.syncToHealth(e)
    }

    /// Removes at once; the plate shows "Removed … · Undo" for a few seconds instead of asking first.
    func remove(_ e: LogEntry) {
        guard let context, !e.isImported else { return }
        touch()
        let snapshot = EntrySnapshot(e)
        let meal = e.meal, name = e.displayName
        if selected == e.id { selected = nil }
        FoodRepository.removeFromHealth(e)
        context.delete(e)
        try? context.save()
        undoAction = { [weak self] in
            guard let context = self?.context else { return }
            let back = snapshot.restore()
            context.insert(back)
            try? context.save()
            FoodRepository.syncToHealth(back)
        }
        flash = PlatesFlash(meal: meal, text: "Removed \(name)", canUndo: true)
    }

    func undo() {
        undoAction?()
        undoAction = nil
        flash = nil
    }

    func setComplete(_ on: Bool, day: Date) {
        guard let context else { return }
        touch()
        FoodRepository.setComplete(on, day: day, context: context)
    }
}

/// Enough of a removed entry to put it back exactly.
private struct EntrySnapshot {
    let food: FoodItem?, quickAdd: Nutrition?, grams: Double, servings: Double?, prep: FoodState, unit: PortionUnit, amount: Double
    let extras: [String: Double], title: String, sourceName: String, meal: Meal, timestamp: Date, day: Date

    init(_ e: LogEntry) {
        food = e.food; quickAdd = e.quickAdd; grams = e.grams; servings = e.servings; prep = e.prep; unit = e.unit; amount = e.amount
        extras = e.extras; title = e.title; sourceName = e.sourceName; meal = e.meal; timestamp = e.timestamp; day = e.day
    }

    func restore() -> LogEntry {
        let e = LogEntry(food: food, grams: grams, meal: meal, timestamp: timestamp)
        e.day = day
        e.quickAdd = quickAdd; e.servings = servings; e.prep = prep; e.unit = unit; e.amount = amount
        e.extras = extras; e.title = title; e.sourceName = sourceName
        return e
    }
}

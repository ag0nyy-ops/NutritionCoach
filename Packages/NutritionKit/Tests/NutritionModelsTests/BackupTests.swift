import XCTest
import SwiftData
import NutritionCore
@testable import NutritionModels

@MainActor final class BackupTests: XCTestCase {
    /// Whole seconds: the file keeps dates to the millisecond, so fixtures avoid sub-millisecond parts.
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)      // 2026-09-21 14:13:20 UTC
    private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private let mfpKey = "com.myfitnesspal|123"
    private let riceFdcID = "168932"

    private func freshDefaults() -> UserDefaults {
        let name = "backup-tests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    /// One of everything the store holds.
    private func seed(_ ctx: ModelContext) throws {
        let rice = FoodItem(name: "Rice, \"jasmine\"", source: .usda, per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3, fiber: 0.4),
                            servingGrams: 158, servingLabel: "1 cup", state: .cooked)
        rice.brand = "Mahatma"; rice.externalID = riceFdcID; rice.micros = ["potassium": 35]; rice.cookedYield = 2.9
        rice.lastAmount = 1; rice.lastUnit = .servings; rice.isFavorite = true; rice.useCount = 4; rice.lastUsed = t0
        ctx.insert(rice)

        let lunch = LogEntry(food: rice, grams: 300, meal: .lunch, timestamp: t0.addingTimeInterval(12 * 3600), calendar: utc)
        lunch.servings = 1.9; lunch.unit = .grams; lunch.amount = 300
        ctx.insert(lunch)
        let quick = LogEntry(food: nil, grams: 0, meal: .snacks, timestamp: t0.addingTimeInterval(86_400), calendar: utc)
        quick.quickAdd = Nutrition(kcal: 250, protein: 20, carbs: 10, fat: 12)
        ctx.insert(quick)
        let imported = LogEntry(food: nil, grams: 0, meal: .dinner, timestamp: t0.addingTimeInterval(2 * 86_400), calendar: utc)
        imported.quickAdd = Nutrition(kcal: 600, protein: 40, carbs: 50, fat: 20); imported.extras = ["sodium": 1200]
        imported.title = "Chipotle bowl"; imported.sourceName = "MyFitnessPal"; imported.healthKey = mfpKey
        ctx.insert(imported)

        ctx.insert(WeightEntry(date: t0, kg: 84.2, source: "healthkit", healthKitUUID: UUID(), sourceName: "Withings"))
        ctx.insert(BodyMetricEntry(kind: .bodyFat, date: t0, value: 18.5, healthKitUUID: UUID(), sourceName: "Withings"))
        ctx.insert(Recipe(name: "Mactein", ingredients: [RecipeIngredient(foodID: rice.id, name: "Rice", grams: 200, total: Nutrition(kcal: 260, protein: 5.4, carbs: 56, fat: 0.6))],
                          cookedGrams: 450, servings: 3))
        ctx.insert(DayStatus(day: utc.startOfDay(for: t0), isComplete: true))
        let target = DailyTarget(effectiveFrom: t0, kcal: 2400, protein: 180, carbs: 250, fat: 70)
        target.source = "checkin"
        ctx.insert(target)
        ctx.insert(ExpenditureEstimate(date: t0, kcal: 2850, confidence: 0.7))
        ctx.insert(Goal(kind: .lose, startKg: 86, goalKg: 80, rateKgPerWeek: -0.5, startDate: t0))
        let ci = CheckIn(date: t0.addingTimeInterval(7 * 86_400), oldExpenditure: 2800, newExpenditure: 2850, oldKcal: 2300, newKcal: 2400, trendKg: 84)
        ci.accepted = true; ci.appliedTargetID = target.id; ci.proposalJSON = "{\"headline\":\"Up 100\"}"
        ci.oldProtein = 175; ci.oldCarbs = 240; ci.oldFat = 65; ci.oldSource = "plan"
        ctx.insert(ci)
        try ctx.save()
    }

    // MARK: JSON

    func test_jsonRoundTripKeepsEveryField() throws {
        let container = try SharedStore.makeContainer(inMemory: true)
        try seed(container.mainContext)
        let b = try NutritionBackup.make(from: container.mainContext, appVersion: "1.0 (1)", defaults: freshDefaults(), now: t0,
                                         timeZone: TimeZone(identifier: "America/Chicago")!)
        XCTAssertEqual(b.logEntries.count, 3)
        XCTAssertEqual(b.recordCount, 12)
        XCTAssertEqual(b.logEntries[0].name, "Rice, \"jasmine\"")
        XCTAssertEqual(b.logEntries[0].foodID, b.foods[0].id)
        XCTAssertEqual(b.logEntries[1].name, "Quick Add")
        XCTAssertEqual(b.logEntries[1].total.kcal, 250)
        XCTAssertEqual(b.timeZone, "America/Chicago")

        let data = try b.jsonData()
        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(top["format"] as? String, NutritionBackup.formatID)
        XCTAssertEqual(top["schemaVersion"] as? Int, 1)
        XCTAssertEqual(top["exportedAt"] as? String, "2026-09-21T14:13:20.000Z")

        XCTAssertEqual(try NutritionBackup.decode(data), b)
        withExtendedLifetime(container) {}
    }

    func test_datesKeepMilliseconds() throws {
        var b = NutritionBackup()
        b.exportedAt = Date(timeIntervalSince1970: 1_790_000_000.25)
        let back = try NutritionBackup.decode(b.jsonData())
        XCTAssertEqual(back.exportedAt.timeIntervalSince1970, 1_790_000_000.25, accuracy: 0.001)
    }

    func test_decodeRejectsOtherFilesAndNewerVersions() throws {
        XCTAssertThrowsError(try NutritionBackup.decode(Data("{\"hello\":1}".utf8))) { XCTAssertEqual($0 as? BackupError, .notABackup) }
        XCTAssertThrowsError(try NutritionBackup.decode(Data("not json".utf8))) { XCTAssertEqual($0 as? BackupError, .notABackup) }
        let newer = Data("{\"format\":\"\(NutritionBackup.formatID)\",\"schemaVersion\":99}".utf8)
        XCTAssertThrowsError(try NutritionBackup.decode(newer)) { XCTAssertEqual($0 as? BackupError, .newerVersion(99)) }
        let truncated = Data("{\"format\":\"\(NutritionBackup.formatID)\",\"schemaVersion\":1}".utf8)
        XCTAssertThrowsError(try NutritionBackup.decode(truncated)) {
            guard case .damaged? = $0 as? BackupError else { return XCTFail("expected .damaged, got \($0)") }
        }
    }

    // MARK: import

    func test_importIntoEmptyStoreRestoresEverythingAndTwiceAddsNothing() throws {
        let src = try SharedStore.makeContainer(inMemory: true)
        try seed(src.mainContext)
        let b = try NutritionBackup.make(from: src.mainContext, defaults: freshDefaults(), now: t0)

        let dst = try SharedStore.makeContainer(inMemory: true)
        let r = try b.merge(into: dst.mainContext, defaults: freshDefaults())
        XCTAssertEqual(r.added, b.recordCount)
        XCTAssertEqual(r.logEntries, 3); XCTAssertEqual(r.weights, 1); XCTAssertEqual(r.foods, 1)
        XCTAssertEqual(r.skipped, 0)

        // Read back: same ids, same links, same nutrition, field for field.
        XCTAssertEqual(try NutritionBackup.make(from: dst.mainContext, defaults: freshDefaults(), now: t0), b)
        let lunch = try XCTUnwrap(try dst.mainContext.fetch(FetchDescriptor<LogEntry>()).first { $0.meal == .lunch })
        XCTAssertEqual(lunch.food?.name, "Rice, \"jasmine\"")
        XCTAssertEqual(lunch.nutrition, b.logEntries[0].total)

        let again = try b.merge(into: dst.mainContext, defaults: freshDefaults())
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.skipped, b.recordCount)
        XCTAssertEqual(try dst.mainContext.fetch(FetchDescriptor<LogEntry>()).count, 3)
        withExtendedLifetime([src, dst]) {}
    }

    func test_importSkipsHealthDuplicatesReusesCachedFoodsAndKeepsOneActiveGoal() throws {
        let src = try SharedStore.makeContainer(inMemory: true)
        try seed(src.mainContext)
        let b = try NutritionBackup.make(from: src.mainContext, defaults: freshDefaults(), now: t0)

        // A fresh install that already re-imported some Health data and has a goal of its own.
        let dst = try SharedStore.makeContainer(inMemory: true)
        let ctx = dst.mainContext
        ctx.insert(WeightEntry(date: t0, kg: 84.2, source: "healthkit", healthKitUUID: b.weights[0].healthKitUUID, sourceName: "Withings"))
        let again = LogEntry(food: nil, grams: 0, meal: .dinner, timestamp: t0.addingTimeInterval(2 * 86_400), calendar: utc)
        again.healthKey = mfpKey
        ctx.insert(again)
        let cached = FoodItem(name: "Rice (cached)", source: .usda, per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3))
        cached.externalID = riceFdcID
        ctx.insert(cached)
        let current = Goal(kind: .gain, startKg: 84, goalKg: 88, rateKgPerWeek: 0.25, startDate: t0.addingTimeInterval(30 * 86_400))
        ctx.insert(current)
        try ctx.save()

        let r = try b.merge(into: ctx, defaults: freshDefaults())
        XCTAssertEqual(r.weights, 0)
        XCTAssertEqual(r.foods, 0)
        XCTAssertEqual(r.logEntries, 2)
        XCTAssertEqual(r.skipped, 3)

        XCTAssertEqual(try ctx.fetch(FetchDescriptor<WeightEntry>()).count, 1)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<FoodItem>()).count, 1)
        let lunch = try XCTUnwrap(try ctx.fetch(FetchDescriptor<LogEntry>()).first { $0.meal == .lunch })
        XCTAssertEqual(lunch.food?.name, "Rice (cached)")

        let goals = try ctx.fetch(FetchDescriptor<Goal>())
        XCTAssertEqual(goals.count, 2)
        XCTAssertEqual(goals.filter(\.isActive).map(\.id), [current.id])
        withExtendedLifetime([src, dst]) {}
    }

    func test_settingsKeepTheirTypesSkipSecretsAndNeverOverwrite() throws {
        let src = freshDefaults()
        src.set("kg", forKey: SettingsKey.weightUnit)
        src.set(0.12, forKey: SettingsKey.trendAlpha)
        src.set(false, forKey: SettingsKey.dampenOutliers)
        src.set(3, forKey: SettingsKey.checkInWeekday)
        src.set("secret", forKey: SettingsKey.usdaKey)
        src.set(true, forKey: SettingsKey.healthEnabled)

        let container = try SharedStore.makeContainer(inMemory: true)
        let b = try NutritionBackup.make(from: container.mainContext, defaults: src, now: t0)
        XCTAssertEqual(b.settings[SettingsKey.weightUnit], .string("kg"))
        XCTAssertEqual(b.settings[SettingsKey.trendAlpha], .double(0.12))
        XCTAssertEqual(b.settings[SettingsKey.dampenOutliers], .bool(false))
        XCTAssertEqual(b.settings[SettingsKey.checkInWeekday], .int(3))
        XCTAssertNil(b.settings[SettingsKey.usdaKey])
        XCTAssertNil(b.settings[SettingsKey.healthEnabled])

        let back = try NutritionBackup.decode(b.jsonData())
        XCTAssertEqual(back.settings, b.settings)

        let dst = freshDefaults()
        dst.set("lb", forKey: SettingsKey.weightUnit)                 // already chosen on this iPhone: stays
        let r = try back.merge(into: container.mainContext, defaults: dst)
        XCTAssertEqual(r.settings, 3)
        XCTAssertEqual(dst.string(forKey: SettingsKey.weightUnit), "lb")
        XCTAssertEqual(dst.double(forKey: SettingsKey.trendAlpha), 0.12)
        XCTAssertEqual(dst.object(forKey: SettingsKey.dampenOutliers) as? Bool, false)
        XCTAssertEqual(dst.integer(forKey: SettingsKey.checkInWeekday), 3)
        XCTAssertNil(dst.string(forKey: SettingsKey.usdaKey))
        withExtendedLifetime(container) {}
    }

    // MARK: CSV

    private func logRecord(foodID: UUID?, meal: Meal, at date: Date, name: String, total: Nutrition, grams: Double = 0,
                           amount: Double = 0, servings: Double? = nil, quickAdd: Nutrition? = nil) -> LogRecord {
        LogRecord(id: UUID(), foodID: foodID, quickAdd: quickAdd, grams: grams, servings: servings, prep: .none, unit: .grams, amount: amount,
                  extras: [:], title: "", sourceName: "", healthKey: nil, meal: meal, timestamp: date, day: utc.startOfDay(for: date),
                  name: name, total: total)
    }

    func test_csvHasOneRowPerEntryOldestFirst() {
        let foodID = UUID()
        var b = NutritionBackup()
        b.foods = [FoodRecord(id: foodID, name: "Rice, \"jasmine\"", brand: "=cmd", barcode: nil, externalID: nil, source: .usda, state: .cooked,
                              per100g: Nutrition(kcal: 130, protein: 2.7, carbs: 28, fat: 0.3), servingGrams: 158, servingLabel: "1 cup",
                              cookedYield: 0, micros: [:], lastAmount: 0, lastUnit: .servings, lastPrep: .none,
                              recipeID: nil, isFavorite: false, useCount: 0, lastUsed: nil)]
        let quickTotal = Nutrition(kcal: 250, protein: 20, carbs: 10, fat: 12)
        b.logEntries = [
            logRecord(foodID: foodID, meal: .lunch, at: t0.addingTimeInterval(12 * 3600), name: "Rice, \"jasmine\"",
                      total: Nutrition(kcal: 390, protein: 8.1, carbs: 84, fat: 0.9), grams: 300, amount: 300, servings: 1.9),
            logRecord(foodID: nil, meal: .snacks, at: t0, name: "Quick Add", total: quickTotal, quickAdd: quickTotal),
        ]

        let csv = BackupCSV.foodLog(b, calendar: utc) { $0 == .snacks ? "Snacks" : $0.rawValue.capitalized }
        XCTAssertTrue(csv.hasPrefix(BackupCSV.bom))
        let lines = String(csv.dropFirst(BackupCSV.bom.count)).components(separatedBy: "\r\n")
        XCTAssertEqual(lines, [
            BackupCSV.columns.joined(separator: ","),
            "2026-09-21,14:13,Snacks,Quick Add,,quickAdd,,,,,,250,20,10,12,0,0,0,0,0,",
            "2026-09-22,02:13,Lunch,\"Rice, \"\"jasmine\"\"\",'=cmd,usda,300,grams,300,1.9,,390,8.1,84,0.9,0,0,0,0,0,",
            "",
        ])
    }

    func test_csvFieldsAndNumbers() {
        XCTAssertEqual(BackupCSV.field("plain"), "plain")
        XCTAssertEqual(BackupCSV.field("a,b"), "\"a,b\"")
        XCTAssertEqual(BackupCSV.field("two\nlines"), "\"two\nlines\"")
        XCTAssertEqual(BackupCSV.field("-5 cal", text: true), "'-5 cal")
        XCTAssertEqual(BackupCSV.field("@home, again", text: true), "\"'@home, again\"")
        XCTAssertEqual(BackupCSV.num(12.5), "12.5")
        XCTAssertEqual(BackupCSV.num(3), "3")
        XCTAssertEqual(BackupCSV.num(1234.567, 1), "1234.6")
        XCTAssertEqual(BackupCSV.num(390, 0), "390")
        XCTAssertEqual(BackupCSV.num(-0.001), "0")
        XCTAssertEqual(BackupCSV.num(.nan), "")
    }
}

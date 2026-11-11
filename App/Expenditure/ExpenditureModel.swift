import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// The adaptive expenditure estimate, recomputed from the food log, weigh-ins and profile whenever they change.
/// Apple Watch active and resting energy are never read here.
@MainActor @Observable
final class ExpenditureModel {
    static let shared = ExpenditureModel()
    private(set) var snapshot = ExpenditureSnapshot.empty
    private(set) var loaded = false

    var latest: ExpenditureResult? { snapshot.latest }
    /// The number to show today: yesterday's window, smoothed.
    var kcal: Double? { snapshot.latest?.smoothed }

    func refresh(_ context: ModelContext) async {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -430, to: cal.startOfDay(for: .now))!
        let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day >= cutoff }))) ?? []
        let statuses = (try? context.fetch(FetchDescriptor<DayStatus>(predicate: #Predicate { $0.isComplete }))) ?? []
        let weights = (try? context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let metrics = (try? context.fetch(FetchDescriptor<BodyMetricEntry>(sortBy: [SortDescriptor(\.date)]))) ?? []
        let source = ExpenditureSource(
            days: ExpenditureBuilder.dayIntakes(entries: entries.map { ($0.day, $0.nutrition.kcal, $0.isImported) }, completeDays: Set(statuses.map(\.day))),
            weighIns: weights.map { WeighIn(date: $0.date, kg: $0.kg) },
            bodyFat: metrics.filter { $0.kind == .bodyFat }.map { WeighIn(date: $0.date, kg: $0.value) },
            lean: metrics.filter { $0.kind == .leanMass }.map { WeighIn(date: $0.date, kg: $0.value) },
            profile: EnergyProfile.load(), trendConfig: TrendSettings.config(), unit: TrendSettings.unit)
        let fresh = await Task.detached(priority: .userInitiated) { ExpenditureBuilder.snapshot(source) }.value
        if let kg = fresh.trend.last?.trendKg { StrategyStore.lastTrendKg = kg }          // keeps StrategyStore.coachFloor current for every screen (set before views are told)
        snapshot = fresh
        loaded = true
        #if DEBUG
        let win = weights.filter { $0.date >= (snapshot.latest?.windowStart ?? .distantPast) }
        let lbs = win.map { ($0.date.formatted(.iso8601.year().month().day()), ($0.kg / 0.45359237 * 10).rounded() / 10) }
        let before = weights.filter { $0.date < (snapshot.latest?.windowStart ?? .distantPast) }.suffix(8).map { ($0.date.formatted(.iso8601.year().month().day()), ($0.kg / 0.45359237 * 10).rounded() / 10) }
        debugRaw = "EXPENDITURE beforeWindow(lb)=\(before)\n" + "EXPENDITURE rawWeighIns(lb) first4=\(lbs.prefix(4)) last4=\(lbs.suffix(4)) count=\(win.count); allTimeFirst=\(weights.first?.date.formatted(.iso8601.year().month().day()) ?? "nil") total=\(weights.count)"
        if DebugLaunch.flag("printExpenditure") { print(debugSummary()) }
        #endif
    }

    #if DEBUG
    var debugRaw = ""
    /// `-printExpenditure YES`: one console dump of the latest estimate, for checking against real data from a connected phone.
    func debugSummary() -> String {
        guard let r = snapshot.latest else { return "EXPENDITURE none (state needs profile or no data)" }
        func f(_ v: Double?, _ d: Int = 1) -> String { v.map { $0.formatted(.number.precision(.fractionLength(d)).grouping(.never)) } ?? "nil" }
        var out = ["EXPENDITURE state=\(r.state) smoothed=\(f(r.smoothed, 0)) raw=\(f(r.raw, 0)) seed=\(f(r.seed, 0)) blend=\(f(r.blendWeight, 2)) target=\(f(r.target, 0))"]
        out.append("EXPENDITURE window=\(r.windowStart.formatted(.iso8601.year().month().day()))...\(r.day.formatted(.iso8601.year().month().day())) completeDays=\(r.completeDays) importedComplete=\(r.importedCompleteDays) weighIns=\(r.weighIns) span=\(r.spanDays)")
        out.append("EXPENDITURE avgIntake=\(f(r.avgIntake, 0)) trendStartKg=\(f(r.trendStartKg, 2)) trendEndKg=\(f(r.trendEndKg, 2)) changeKg=\(f(r.trendChangeKg, 2)) density=\(f(r.density, 0)) \(r.densitySource) stored=\(f(r.storedKcalPerDay, 0))")
        out.append("EXPENDITURE regression kgPerWeek=\(f(r.regressionKgPerWeek, 3)) stdErr=\(f(r.regressionStdErrKgPerWeek, 3)) points=\(r.regressionPoints) dropped=\(r.regressionDropped) | trend kgPerWeek=\(f(r.trendKgPerWeek, 3)) | usedChangeKg=\(f(r.changeKg, 2)) disagree=\(r.confidence.disagreement != nil)")
        out.append("EXPENDITURE confidence=\(r.confidence.level.title) score=\(f(r.confidence.score, 2)) uncertainty=\(f(r.confidence.uncertaintyKcal, 0)) weeklyChange=\(f(snapshot.weeklyChange, 0)) shortfalls=\(r.shortfalls)")
        let counts = Dictionary(grouping: r.rows) { x -> String in if x.counted { "counted" } else if case .incomplete(let w) = x.verdict { w.rawValue } else { "outsideSpan" } }.mapValues(\.count)
        out.append("EXPENDITURE days=\(counts)")
        out.append("EXPENDITURE last10=" + snapshot.series.suffix(10).map { f($0.smoothed, 0) }.joined(separator: ","))
        out.append(debugRaw)
        return out.joined(separator: "\n")
    }
    #endif
}

enum ExpenditureText {
    static func kcal(_ v: Double) -> String { NumFmt.grouped(v) }
    /// "2.8k" axis labels.
    static func axis(_ v: Double) -> String { (v / 1000).formatted(.number.precision(.fractionLength(1))) + "k" }
    static func tint(_ l: ConfidenceLevel) -> Color { switch l { case .high: .green; case .medium: .yellow; case .low: .orange } }
    static func tint(_ r: ConfidenceFactor.Rating) -> Color { switch r { case .good: .green; case .fair: .yellow; case .poor: .orange } }

    /// "−1.4 lb/wk" for the weight change the estimate uses (regression through the raw weigh-ins over the span).
    static func trendRate(_ r: ExpenditureResult, _ unit: WeightUnit) -> String? {
        guard let d = r.changeKg ?? r.trendChangeKg, r.spanDays > 0 else { return nil }
        return Fmt.signed(unit.fromKg(d / Double(r.spanDays) * 7)) + " \(unit.rawValue)/wk"
    }

    /// Why confidence was lowered when the smoothed trend and the raw weigh-ins tell different stories.
    static func disagreement(_ d: RateDisagreement, _ unit: WeightUnit) -> String {
        let reg = Fmt.signed(unit.fromKg(d.regressionKgPerWeek)), tr = Fmt.signed(unit.fromKg(d.trendKgPerWeek))
        let se = unit.fromKg(d.standardErrorKgPerWeek).formatted(.number.precision(.fractionLength(2)))
        return "Your raw weigh-ins over this window change \(reg) \(unit.rawValue)/wk, but the smoothed trend says \(tr) (more than 1.5 standard errors apart, ±\(se)). The estimate follows the weigh-ins; confidence is one step lower until they agree."
    }

    static func why(_ f: ConfidenceFactor, span: Int, unit: WeightUnit) -> String {
        let n = Int(f.value.rounded())
        switch f.kind {
        case .completeDays:
            return f.rating == .good ? "\(n) of the last \(span) days were complete and counted."
                : "Only \(n) of the last \(span) days were complete. Mark days complete in the Food Log to sharpen it."
        case .weighIns:
            return f.rating == .good ? "\(n) weigh-ins in the window, enough to track your trend closely."
                : "\(n) weigh-ins in the window. Weighing in most days narrows the estimate."
        case .scaleNoise:
            let u = Int(f.value.rounded())
            return f.rating == .good ? "Your weight is steady enough to pin the estimate to about ±\(u) kcal/day."
                : "Scale noise leaves the estimate about ±\(u) kcal/day uncertain."
        case .imported:
            let pct = Int((f.value * 100).rounded())
            return pct == 0 ? "Every counted day was logged in this app."
                : "\(pct)% of counted days came from Apple Health imports, which can't be marked complete, so they count a little less."
        }
    }
}

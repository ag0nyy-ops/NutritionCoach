#if DEBUG
import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels

/// DEBUG only: every input and intermediate value of today's expenditure estimate, so it can be checked against real data by hand.
struct ExpenditureDebugView: View {
    private var model = ExpenditureModel.shared
    @Environment(\.modelContext) private var context

    private func f(_ v: Double?, _ digits: Int = 1) -> String { v.map { $0.formatted(.number.precision(.fractionLength(digits))) } ?? "nil" }
    private func d(_ date: Date?) -> String { date?.formatted(.dateTime.year().month().day()) ?? "nil" }

    var body: some View {
        List {
            if let r = model.latest {
                Section("Result") {
                    row("state", "\(r.state)")
                    row("window", "\(d(r.windowStart)) → \(d(r.day))")
                    row("smoothed", f(r.smoothed))
                    row("target (seed/data blend)", f(r.target))
                    row("raw (data)", f(r.raw))
                    row("seed", f(r.seed))
                    row("blend weight on data", f(r.blendWeight, 3))
                    row("clamped (move/range)", "\(r.wasClamped)")
                }
                Section("The formula") {
                    row("avg intake (complete days)", f(r.avgIntake))
                    row("trend start", "\(d(r.trendStartDay))  \(f(r.trendStartKg, 2)) kg")
                    row("trend end", "\(d(r.trendEndDay))  \(f(r.trendEndKg, 2)) kg")
                    row("trend change (display)", "\(f(r.trendChangeKg, 2)) kg over \(r.spanDays) d")
                    row("used change (regression)", "\(f(r.changeKg, 2)) kg  ·  \(f(r.regressionKgPerWeek, 3)) ± \(f(r.regressionStdErrKgPerWeek, 3)) kg/wk  ·  \(r.regressionPoints) pts, \(r.regressionDropped) dropped")
                    row("density kcal/kg", "\(f(r.density, 0)) \(String(describing: r.densitySource))")
                    row("stored kcal/day", f(r.storedKcalPerDay))
                    row("raw = avg − stored", "\(f(r.avgIntake)) − \(f(r.storedKcalPerDay)) = \(f(r.raw))")
                }
                Section("Counts") {
                    row("complete (counted)", "\(r.completeDays)  (imported \(r.importedCompleteDays))")
                    row("weigh-ins in span", "\(r.weighIns)")
                    row("usual kcal (median ≥1000)", f(r.usualKcal, 0))
                    row("shortfalls", r.shortfalls.isEmpty ? "none" : r.shortfalls.joined(separator: "; "))
                }
                Section("Confidence") {
                    row("level / score", "\(r.confidence.level.title) / \(f(r.confidence.score, 2))")
                    row("± kcal/day", f(r.confidence.uncertaintyKcal, 0))
                    ForEach(r.confidence.factors, id: \.kind) { row($0.kind.rawValue, "\(f($0.value, 2))  \($0.rating)") }
                }
                Section("Days in the window") {
                    ForEach(r.rows.reversed(), id: \.day) { x in
                        HStack(alignment: .firstTextBaseline) {
                            Text(x.day.formatted(.dateTime.month().day())).frame(width: 52, alignment: .leading)
                            Text(x.intake.map { "\(NumFmt.int($0.kcal)) kcal · \($0.entries)×" + ($0.importedKcal > 0 ? " · \(Int($0.importedShare * 100))% imp" : "") + ($0.markedComplete ? " · ✓" : "") } ?? "—")
                                .foregroundStyle(.secondary).lineLimit(2)
                            Spacer(minLength: 4)
                            Text(x.counted ? "counted" : (x.verdict.isComplete ? "outside span" : { if case .incomplete(let why) = x.verdict { why.text } else { "" } }()))
                                .foregroundStyle(x.counted ? .green : .orange).font(.caption)
                        }
                        .font(.footnote.monospacedDigit())
                    }
                }
                Section("Config") {
                    let c = ExpenditureConfig(unit: model.snapshot.unit)
                    row("unit", model.snapshot.unit.rawValue)
                    row("window / min complete", "\(c.windowDays) / \(c.minCompleteDays)")
                    row("blend", "prior weight = 1 − complete days / \(c.windowDays)")
                    row("EWMA / max move", "\(c.smoothing) / \(Int(c.maxDailyMove)) kcal/day")
                    row("profile", EnergyProfile.load().map { "\($0.sex) \(f($0.age(on: .now), 1)) y \(f($0.heightCm, 0)) cm \($0.activity)" } ?? "none")
                }
                Section("Last 14 smoothed values") {
                    ForEach(model.snapshot.series.suffix(14).reversed(), id: \.day) { x in
                        row(d(x.day), "\(f(x.smoothed, 0))  raw \(f(x.raw, 0))  \(x.state)")
                    }
                }
            } else {
                Text("No estimate yet").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Expenditure inputs").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await model.refresh(context) }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(k).font(.footnote); Spacer(minLength: 8)
            Text(v).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}
#endif

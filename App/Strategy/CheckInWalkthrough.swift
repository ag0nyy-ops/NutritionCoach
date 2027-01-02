import SwiftUI
import SwiftData
import NutritionCore
import NutritionModels
import HealthDesign

/// The weekly check-in as pages: your week, what changed and why, what to improve, then the choice.
struct CheckInWalkthrough: View {
    let proposal: CheckInProposal
    let checkIn: CheckIn
    let trendChange: String
    let accept: () -> Void
    let keep: () -> Void
    let tweak: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    private var model = ExpenditureModel.shared
    @State private var page = 0
    @State private var review: WeekReview?

    init(proposal: CheckInProposal, checkIn: CheckIn, trendChange: String, accept: @escaping () -> Void, keep: @escaping () -> Void, tweak: @escaping () -> Void) {
        self.proposal = proposal; self.checkIn = checkIn; self.trendChange = trendChange; self.accept = accept; self.keep = keep; self.tweak = tweak
    }

    private let titles = ["Your Week", "What Changed", "To Improve", "Your Targets"]

    var body: some View {
        NavigationStack {
            List {
                switch page {
                case 0: weekPage
                case 1: changePage
                case 2: improvePage
                default: targetPage
                }
            }
            .navigationTitle(titles[page]).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if page == 0 { Button("Close", systemImage: "xmark") { dismiss() }.tint(.primary) }
                    else { Button("Back", systemImage: "chevron.left") { page -= 1 }.tint(.primary) }
                }
                ToolbarItem(placement: .topBarTrailing) { Text("\(page + 1) of \(titles.count)").font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
            }
            .safeAreaInset(edge: .bottom) {
                if page < titles.count - 1 {
                    Button { page += 1 } label: { Text("Next").frame(maxWidth: .infinity) }
                        .buttonStyle(.healthPrimary).padding(.horizontal, 16).padding(.bottom, 8)
                }
            }
            .task { load() }
        }
    }

    @ViewBuilder private var weekPage: some View {
        if let r = review {
            Section {
                LabeledContent("Days counted", value: "\(r.countedDays) of 7")
                if let a = r.averageKcal { LabeledContent("Average eaten", value: "\(NumFmt.grouped(a)) kcal") }
                LabeledContent("Target", value: "\(NumFmt.grouped(r.targetKcal)) kcal")
                if r.proteinTarget > 0 { LabeledContent("Protein days", value: "\(r.proteinDays) of \(r.countedDays)") }
                LabeledContent("Weigh-ins", value: "\(r.weighIns)")
                LabeledContent("Trend weight", value: trendChange)
            } footer: { Text("Half-logged days aren't counted unless you confirm them in the Food Log.") }
        }
    }

    private var changePage: some View {
        Group {
            Section {
                Text(proposal.headline).font(.headline)
                LabeledContent("Burn estimate", value: "\(NumFmt.grouped(checkIn.oldExpenditure)) → \(NumFmt.grouped(checkIn.newExpenditure)) kcal")
                if let c = model.latest?.confidence {
                    LabeledContent("Confidence", value: c.level.title)
                }
            }
            if !proposal.reasons.isEmpty {
                Section("Why") { ForEach(proposal.reasons, id: \.self) { Text($0).font(.subheadline) } }
            }
            if let short = model.latest?.shortfalls, !short.isEmpty {
                Section("What would make it surer") { ForEach(short, id: \.self) { Text($0).font(.footnote).foregroundStyle(.secondary) } }
            }
        }
    }

    @ViewBuilder private var improvePage: some View {
        if let r = review {
            if r.improvements.isEmpty {
                Section { Label("A solid week. Nothing stands out to fix.", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            } else {
                Section { ForEach(r.improvements, id: \.self) { Label($0, systemImage: "arrow.up.circle.fill") } }
            }
        }
    }

    @ViewBuilder private var targetPage: some View {
        Section {
            LabeledContent("Now", value: "\(NumFmt.grouped(proposal.currentKcal)) kcal")
            LabeledContent("Suggested", value: "\(NumFmt.grouped(proposal.newKcal)) kcal")
            LabeledContent("Protein · Carbs · Fat", value: "\(NumFmt.int(proposal.macros.protein)) · \(NumFmt.int(proposal.macros.carbs)) · \(NumFmt.int(proposal.macros.fat)) g")
        }
        Section {
            if checkIn.accepted != nil {
                Text(checkIn.accepted == true ? "Targets updated." : "Keeping your current targets.").foregroundStyle(.secondary)
                Button("Done") { dismiss() }
            } else {
                if proposal.action != .keep {
                    Button("Accept New Targets") { accept(); dismiss() }.fontWeight(.semibold)
                }
                Button("Keep Current") { keep(); dismiss() }
                Button("Edit…") { dismiss(); tweak() }
            }
        }
    }

    /// The last 7 full days: only days that counted toward the burn estimate, so a half-logged day doesn't drag the average down.
    private func load() {
        let counted = (model.latest?.rows.suffix(7).filter { $0.verdict.isComplete } ?? []).map(\.day)
        let days: [WeekReview.Day] = counted.compactMap { day in
            let d = Calendar.current.startOfDay(for: day)
            let entries = (try? context.fetch(FetchDescriptor<LogEntry>(predicate: #Predicate { $0.day == d }))) ?? []
            guard !entries.isEmpty else { return nil }
            let total = entries.totals
            return WeekReview.Day(kcal: total.kcal, protein: total.protein, sodiumMg: total.sodiumMg)
        }
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        let weighIns = (try? context.fetchCount(FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.date >= weekAgo }))) ?? 0
        let target = ((try? context.fetch(FetchDescriptor<DailyTarget>())) ?? []).current(on: .now)
        review = WeekReview(days: days, targetKcal: target?.kcal ?? proposal.currentKcal, proteinTarget: target?.protein ?? 0, weighIns: weighIns)
    }
}

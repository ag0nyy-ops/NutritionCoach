import SwiftUI
import HealthKit
import HealthKitUI
import NutritionCore
import NutritionModels
import HealthDesign

/// Apple's own Activity rings, drawn by `HKActivityRingView` (colours untouched), fed by `HKActivitySummaryQuery`. Display only: nothing here
/// touches the coach or the expenditure. Health is only read after you allow it (the Settings row or Add Card), never on its own, and with no data
/// or no access the card is simply not in the layout.
@MainActor @Observable final class ActivityRingsModel {
    static let shared = ActivityRingsModel()
    private(set) var summary: HKActivitySummary?
    private let store = HKHealthStore()
    private var query: HKActivitySummaryQuery?
    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    var enabled: Bool { SharedStore.defaults.bool(forKey: SettingsKey.activityCardEnabled) }

    /// Asks Health for read access to activity summaries (a system sheet, only when you ask for the card). Returns after the sheet is answered.
    func requestAccess() async {
        guard isAvailable else { return }
        _ = try? await store.requestAuthorization(toShare: [], read: [HKObjectType.activitySummaryType()])
        SharedStore.defaults.set(true, forKey: SettingsKey.activityCardEnabled)
        start()
    }

    /// Today's summary, kept live. No access just means no results (HealthKit never says whether a read was denied).
    func start() {
        #if DEBUG
        if DebugLaunch.flag("activityDemo") { summary = Self.demo(watch: !DebugLaunch.flag("activityPhoneOnly")); return }
        #endif
        guard isAvailable, enabled, query == nil else { return }
        var c = Calendar.current.dateComponents([.year, .month, .day], from: .now); c.calendar = .current; c.era = 1
        let q = HKActivitySummaryQuery(predicate: HKQuery.predicateForActivitySummary(with: c)) { [weak self] _, results, _ in
            let latest = results?.last; nonisolated(unsafe) let box = latest
            Task { @MainActor in self?.summary = box }
        }
        q.updateHandler = { [weak self] _, results, _ in
            let latest = results?.last; nonisolated(unsafe) let box = latest
            Task { @MainActor in self?.summary = box }
        }
        store.execute(q); query = q
    }

    func stop() { if let q = query { store.stop(q); query = nil } }

    #if DEBUG
    /// `-activityDemo YES` (and `-activityPhoneOnly YES`): made-up numbers to check the layout on a device that has no Watch data. Display only.
    static func demo(watch: Bool) -> HKActivitySummary {
        let s = HKActivitySummary()
        s.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: 412)
        s.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 500)
        if watch {
            s.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: 24); s.exerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 30)
            s.appleStandHours = HKQuantity(unit: .count(), doubleValue: 9); s.standHoursGoal = HKQuantity(unit: .count(), doubleValue: 12)
        }
        return s
    }
    #endif
}

/// The real ring view, wrapped.
struct ActivityRingView: UIViewRepresentable {
    let summary: HKActivitySummary
    func makeUIView(context: Context) -> HKActivityRingView { let v = HKActivityRingView(); v.setContentHuggingPriority(.required, for: .horizontal); return v }
    func updateUIView(_ v: HKActivityRingView, context: Context) { v.setActivitySummary(summary, animated: true) }
}

/// Black card, standard margins. Shows only what HealthKit returned: all three rings and their numbers for a Watch wearer, Move alone for an iPhone.
struct ActivityRingsCard: View {
    let summary: HKActivitySummary

    private var moveIsTime: Bool { summary.activityMoveMode == .appleMoveTime }
    private var move: (Double, Double) { moveIsTime ? (q(summary.appleMoveTime, .minute()), q(summary.appleMoveTimeGoal, .minute())) : (q(summary.activeEnergyBurned, .kilocalorie()), q(summary.activeEnergyBurnedGoal, .kilocalorie())) }
    private func q(_ x: HKQuantity?, _ u: HKUnit) -> Double { x?.doubleValue(for: u) ?? 0 }

    private var rows: [(ActivityRows.Metric, String, String)] {
        let exerciseGoal = summary.exerciseTimeGoal.map { $0.doubleValue(for: .minute()) }, standGoal = summary.standHoursGoal.map { $0.doubleValue(for: .count()) }
        return ActivityRows.visible(moveGoal: move.1, exerciseGoal: exerciseGoal, standGoal: standGoal).map { m in
            switch m {
            case .move: (m, "Move", "\(NumFmt.grouped(move.0)) / \(NumFmt.grouped(move.1)) \(moveIsTime ? "MIN" : "CAL")")
            case .exercise: (m, "Exercise", "\(NumFmt.grouped(q(summary.appleExerciseTime, .minute()))) / \(NumFmt.grouped(exerciseGoal ?? 0)) MIN")
            case .stand: (m, "Stand", "\(NumFmt.grouped(q(summary.appleStandHours, .count()))) / \(NumFmt.grouped(standGoal ?? 0)) HRS")
            }
        }
    }

    /// The colours HKActivityRingView draws its rings in.
    private func ringColor(_ m: ActivityRows.Metric) -> Color {
        switch m {
        case .move: Color(.sRGB, red: 0.98, green: 0.07, blue: 0.31)
        case .exercise: Color(.sRGB, red: 0.57, green: 0.91, blue: 0.16)
        case .stand: Color(.sRGB, red: 0.12, green: 0.92, blue: 0.94)
        }
    }

    var body: some View {
        // the numbers beside the rings while they fit at full size, under them otherwise (bigger text, Bold Text, Display Zoom)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { ringsView; numbers }
            VStack(alignment: .leading, spacing: 16) { ringsView.frame(maxWidth: .infinity); numbers }
        }
        .padding(16)
        .background(Color.black, in: .rect(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Color.white.opacity(0.08)))
        .accessibilityIgnoresInvertColors()          // Fitness's black card and ring colours, which Smart Invert would turn white and into their opposites
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rows.map { "\($0.1) \($0.2.lowercased())" }.joined(separator: ", "))
    }

    private var ringsView: some View { ActivityRingView(summary: summary).frame(width: 118, height: 118) }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.0) { m, title, value in
                // Fitness's layout: the ring's name in white, its numbers in the ring's own colour, rounded
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text(value).font(.system(.title3, design: .rounded, weight: .semibold)).foregroundStyle(ringColor(m)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

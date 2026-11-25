import SwiftUI
import HealthDesign

/// The Food tab while the five food log designs are compared: swipe between them, or tap the arrows on the strip above the tab bar.
/// The page you were on is kept, so the app opens where you left it.
struct FoodLogCompare: View {
    enum Design: Int, CaseIterable, Identifiable {
        case timeline = 1, commandBar, mealPlates, macroBudget, ledger
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .timeline: "Timeline"
            case .commandBar: "Command bar"
            case .mealPlates: "Meal plates"
            case .macroBudget: "Macro budget"
            case .ledger: "Ledger"
            }
        }
    }

    @AppStorage("foodLogCompare.page") private var page = Design.timeline.rawValue

    var body: some View {
        TabView(selection: $page) {
            FoodLogDesign1Timeline().tag(Design.timeline.rawValue)
            FoodLogDesign2CommandBar().tag(Design.commandBar.rawValue)
            FoodLogDesign3MealPlates().tag(Design.mealPlates.rawValue)
            FoodLogDesign4MacroBudget().tag(Design.macroBudget.rawValue)
            FoodLogDesign5Ledger().tag(Design.ledger.rawValue)
        }
        // the system dots would sit on top of each design's own bottom bar, so the strip below carries the index instead
        .tabViewStyle(.page(indexDisplayMode: .never))
        .safeAreaInset(edge: .bottom, spacing: 0) { switcher }
        .sensoryFeedback(.selection, trigger: page)
        .accessibilityIdentifier("foodlog-compare")
    }

    private var current: Design { Design(rawValue: page) ?? .timeline }

    /// "‹  ● ○ ○ ○ ○  Design 1 · Timeline  ›"
    private var switcher: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button("Previous design", systemImage: "chevron.left") { move(-1) }
                .labelStyle(.iconOnly).disabled(page <= Design.timeline.rawValue)
            HStack(spacing: Theme.Spacing.xxs + 2) {
                ForEach(Design.allCases) { d in
                    Circle()
                        .fill(d.rawValue == page ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            Text("Design \(current.rawValue) · \(current.title)")
                .font(Theme.Typography.footnote.weight(.semibold))
                .lineLimit(1)
                .contentTransition(.opacity)
                .accessibilityIdentifier("foodlog-compare-label")
            Button("Next design", systemImage: "chevron.right") { move(1) }
                .labelStyle(.iconOnly).disabled(page >= Design.ledger.rawValue)
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.borderless)
        .padding(.horizontal, Theme.Spacing.md).padding(.vertical, Theme.Spacing.xs)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, Theme.Spacing.xxs)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Food log design \(current.rawValue) of \(Design.allCases.count), \(current.title)")
    }

    private func move(_ step: Int) {
        let next = min(max(page + step, Design.timeline.rawValue), Design.ledger.rawValue)
        withAnimation(Theme.Motion.snappy) { page = next }
    }
}

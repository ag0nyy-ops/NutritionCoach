import SwiftUI

#if DEBUG
/// Debug only (Settings > Advanced > Ring Preview, or `-openRoute ringsPreview`): the rings at 0 / 50 / 100 / 150 / 200%, a slider that
/// moves them live (to check they animate from where they are, never from zero), and Replay for the staggered first-appearance fill.
struct RingsPreviewScreen: View {
    @State private var replay = 0
    @State private var live = 0.6
    @State private var style = 0

    private func specs(_ f: Double) -> [RingSpec] {
        [RingSpec(id: "calories", fraction: f, color: .calories, lapColor: .caloriesOver, glyph: "flame.fill"),
         RingSpec(id: "carbs", fraction: f, color: .carbs, glyph: "leaf.fill"),
         RingSpec(id: "protein", fraction: f, color: .protein, glyph: "fish.fill"),
         RingSpec(id: "fat", fraction: f, color: .fat, glyph: "drop.fill")]
    }

    var body: some View {
        List {
            Section {
                Button("Replay Fill Animation", systemImage: "arrow.clockwise") { replay += 1 }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Live: \(Int(live * 100))%").font(.headline).monospacedDigit()
                    Slider(value: $live, in: 0...2.5)
                    ConcentricRings(rings: specs(live), size: 170).frame(maxWidth: .infinity)
                }
                .padding(.vertical, 6)
            } header: { Text("Live") } footer: { Text("Drag past 100%: the second lap draws on top with a shadow on the leading cap. Calories' second lap is amber. Turn on Reduce Motion in Accessibility to see the fade version.") }
            Section("Fixed levels") {
                ForEach([0.0, 0.5, 1.0, 1.5, 2.0], id: \.self) { f in
                    HStack(spacing: 18) {
                        ConcentricRings(rings: specs(f), size: 120, replay: replay)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Int(f * 100))%").font(.title2.weight(.bold)).monospacedDigit()
                            Text(f == 0 ? "empty tracks" : (f < 1 ? "partial" : (f == 1 ? "exactly full" : "\(Int((f - 1) * 100))% on a second lap"))).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Ring Preview").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
#endif

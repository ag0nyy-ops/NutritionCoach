import SwiftUI
import NutritionCore

extension Color {
    init(rgb c: RGB) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1) }
}

#if DEBUG
/// Debug only (Settings > Debug > Ring Preview, or `-openRoute ringsPreview`): the rings at 0 / 50 / 100 / 150 / 200%, a slider that moves
/// them live (to check they animate from where they are, never from zero), Replay for the staggered first-appearance fill, the overshoot colour
/// grid (100 / 125 / 150 / 200% for every ring, dark and light), the three fat end-colour options, and a colour-vision-deficiency pass.
struct RingsPreviewScreen: View {
    @State private var replay = 0
    @State private var live = 0.6
    @State private var vision = ColorVision.normal
    @State private var fatEnd = RingOvershoot.defaultFatEnd

    private func specs(_ f: Double) -> [RingSpec] {
        RingColorMetric.allCases.map { m in spec(m, f) }
    }
    private func spec(_ m: RingColorMetric, _ f: Double, fatEnd: RingOvershoot.FatEnd? = nil) -> RingSpec {
        let base = RingOvershoot.base(m)
        return RingSpec(id: m.rawValue, fraction: f, color: Color(rgb: vision.apply(base)), metric: m, glyph: glyph(m), vision: vision, fatEnd: fatEnd ?? self.fatEnd)
    }
    private func glyph(_ m: RingColorMetric) -> String { switch m { case .calories: "flame.fill"; case .protein: "fish.fill"; case .carbs: "leaf.fill"; case .fat: "drop.fill" } }
    private let levels: [Double] = [1.0, 1.25, 1.5, 2.0]

    var body: some View {
        ScrollViewReader { proxy in
        List {
            Section {
                Button("Replay Fill Animation", systemImage: "arrow.clockwise") { replay += 1 }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Live: \(Int(live * 100))%").font(.headline).monospacedDigit()
                    Slider(value: $live, in: 0...2.5)
                    ConcentricRings(rings: specs(live), size: 170, replay: replay).frame(maxWidth: .infinity)
                }
                .padding(.vertical, 6)
            } header: { Text("Live") } footer: { Text("Drag past 100%: the second lap draws on top with a shadow on the leading cap, and each ring's colour shifts by its own rule. Turn on Reduce Motion in Accessibility to see the fade version.") }

            Section {
                Picker("Colour vision", selection: $vision) { ForEach(ColorVision.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }
                Picker("Fat end colour", selection: $fatEnd) { ForEach(RingOvershoot.FatEnd.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
            } header: { Text("Overshoot colours") } footer: { Text("Calories: green, amber at 125%, muted red at 150%. Fat: base to the end colour by 150%. Carbs: flat until 150%, then a warm shift. Protein never changes.") }

            Section("Dark") { grid.padding(.vertical, 8).listRowBackground(Color.black).environment(\.colorScheme, .dark) }.id("dark")
            Section("Light") { grid.padding(.vertical, 8).listRowBackground(Color.white).environment(\.colorScheme, .light) }.id("light")

            Section {
                HStack(spacing: 18) {
                    ForEach(RingOvershoot.FatEnd.allCases, id: \.self) { e in
                        VStack(spacing: 4) {
                            ConcentricRings(rings: [spec(.fat, 1.5, fatEnd: e)], size: 70, replay: replay)
                            Text(e.rawValue).font(.caption2)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            } header: { Text("Fat end colour options at 150%") }.id("fat")

            Section("Fixed levels, all four rings") {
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
        .task { if let t = UserDefaults.standard.string(forKey: "ringsPreviewScroll") { try? await Task.sleep(for: .seconds(1.6)); proxy.scrollTo(t, anchor: .top) } }          // `-ringsPreviewScroll dark|light|fat`
        }
        .navigationTitle("Ring Preview").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    /// One row per ring, one column per level.
    private var grid: some View {
        VStack(spacing: 10) {
            HStack { Text("").frame(width: 64); ForEach(levels, id: \.self) { Text("\(Int($0 * 100))%").font(.caption.weight(.semibold)).frame(maxWidth: .infinity) } }
            ForEach(RingColorMetric.allCases, id: \.self) { m in
                HStack {
                    Text(m.rawValue.capitalized).font(.caption.weight(.semibold)).frame(width: 64, alignment: .leading)
                    ForEach(levels, id: \.self) { f in ConcentricRings(rings: [spec(m, f)], size: 62, replay: replay).frame(maxWidth: .infinity) }
                }
            }
        }
        .foregroundStyle(.primary)
    }
}
#endif

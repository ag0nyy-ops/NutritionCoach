import SwiftUI
import NutritionCore

/// How the rings look. Change `RingStyle.current` (one line) to switch the whole app.
enum RingStyle {
    /// `.fitnessMatch`: thick, round-capped, gradient rings with a shadowed tip, laps over the start past 100%, modelled on the Fitness app's proportions.
    case fitnessMatch
    /// `.distinct`: thin, flat, butt-ended rings with gaps; a full ring stays full.
    case distinct

    static let current = RingStyle.fitnessMatch          // the one-line switch: .fitnessMatch or .distinct

    /// Stroke width and gap as a share of the cluster's diameter.
    fileprivate var thickness: CGFloat { self == .fitnessMatch ? 0.094 : 0.076 }
    fileprivate var gap: CGFloat { self == .fitnessMatch ? 0.012 : 0.025 }
    fileprivate var trackOpacity: Double { self == .fitnessMatch ? 0.26 : 0.30 }
}

/// Small symbols that ride on each ring's leading end. Ours, never the Fitness arrows. `.none` hides them.
enum RingGlyphs {
    case symbols, none
    static let current = RingGlyphs.symbols          // .symbols or .none
}

enum RingMotion {
    /// The fill: a spring with a slight settle.
    static let fill = Animation.spring(duration: 1.0, bounce: 0.18)
    /// Outer to inner, so the rings start one after another (about 1 s in all for four rings).
    static let stagger = 0.09
    static let maxLaps = 3.0
}

extension Color {
    init(rgb c: RGB) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1) }
}

struct RingSpec: Identifiable {
    let id: String
    var fraction: Double
    /// The base colour (first lap and track).
    var color: Color
    /// Which overshoot rule the later laps follow (calories amber to red, fat deeper, carbs warm, protein none); nil = same as `color`.
    var metric: RingColorMetric? = nil
    var glyph: String?
    /// Debug preview only: simulate a colour-vision deficiency on the overshoot colours, and pick the fat end colour.
    var vision = ColorVision.normal
    var fatEnd = RingOvershoot.defaultFatEnd

    /// The colour of laps past the first, at a given (animated) progress.
    func overshootColor(_ progress: Double) -> Color {
        guard let metric else { return color }
        let c = vision.apply(RingOvershoot.color(for: metric, progress: progress, fatEnd: fatEnd))
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)
    }
}

/// Concentric rings, first = outermost. One reusable component: any number of rings, any colours; order changes animate.
struct ConcentricRings: View {
    let rings: [RingSpec]
    var size: CGFloat = 160
    var style = RingStyle.current
    var glyphs = RingGlyphs.current
    var onTap: ((String) -> Void)? = nil
    /// Bump to replay the fill from empty (the debug preview uses this).
    var replay = 0
    /// false = drawn at its final value at once (widgets and anywhere nothing animates).
    var animated = true

    var body: some View {
        let t = size * style.thickness, g = size * style.gap
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.element.id) { index, ring in
                let d = size - CGFloat(index) * (t + g) * 2           // outer diameter of this ring
                SingleRing(spec: ring, thickness: t, style: style, glyphs: glyphs, trackOpacity: style.trackOpacity, index: index, replay: replay, animated: animated)
                    .frame(width: d, height: d)
                    .contentShape(Annulus(thickness: t + g))
                    .onTapGesture { onTap?(ring.id) }
            }
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.6), value: rings.map(\.id))
    }
}

private struct SingleRing: View {
    let spec: RingSpec
    let thickness: CGFloat
    let style: RingStyle
    let glyphs: RingGlyphs
    let trackOpacity: Double
    let index: Int
    let replay: Int
    let animated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What is drawn right now (laps). Every change goes through `withAnimation`, so the drawn value is always animated from the previous one.
    @State private var shown: Double
    @State private var visible = false

    init(spec: RingSpec, thickness: CGFloat, style: RingStyle, glyphs: RingGlyphs, trackOpacity: Double, index: Int, replay: Int, animated: Bool) {
        self.spec = spec; self.thickness = thickness; self.style = style; self.glyphs = glyphs; self.trackOpacity = trackOpacity; self.index = index; self.replay = replay; self.animated = animated
        _shown = State(initialValue: animated ? 0 : (style == .fitnessMatch ? min(max(0, spec.fraction), RingMotion.maxLaps) : min(max(0, spec.fraction), 1)))
    }

    private var target: Double { style == .fitnessMatch ? min(max(0, spec.fraction), RingMotion.maxLaps) : min(max(0, spec.fraction), 1) }

    var body: some View {
        ZStack {
            Circle().stroke(spec.color.opacity(trackOpacity), lineWidth: thickness).padding(thickness / 2)
            RingFill(progress: shown, spec: spec, thickness: thickness, style: style, glyphs: glyphs)
        }
        .opacity(reduceMotion && !visible ? 0 : 1)
        .onAppear { if animated { start() } }
        .onChange(of: replay) { _, _ in start() }
        .onChange(of: target) { _, new in update(new) }
    }

    /// On every appearance the fill starts from empty, staggered outer to inner. (Reduce Motion: a plain fade, no sweep.)
    private func start() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { shown = reduceMotion ? target : 0 }
        if reduceMotion { withAnimation(.easeInOut(duration: 0.25)) { visible = true }; return }
        withAnimation(RingMotion.fill.delay(Double(index) * RingMotion.stagger)) { shown = target }
    }

    /// Later changes (food logged, targets changed) animate from where the ring is now, never from zero.
    private func update(_ new: Double) {
        if reduceMotion { withAnimation(.easeInOut(duration: 0.25)) { shown = new } }
        else { withAnimation(RingMotion.fill) { shown = new } }
    }
}

/// The coloured part of a ring: one arc per lap and the leading tip. It is `Animatable`, so the laps, the tip AND the colour (which depends on
/// progress past 100%) are all recomputed every frame from the interpolated value and stay in step during a spring.
private struct RingFill: View, Animatable {
    var progress: Double
    let spec: RingSpec
    let thickness: CGFloat
    let style: RingStyle
    let glyphs: RingGlyphs
    nonisolated var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        let over = spec.overshootColor(progress)
        ZStack {
            ForEach(0..<Int(RingMotion.maxLaps), id: \.self) { lap in
                LapArc(progress: progress, lap: lap)
                    .stroke(gradient(lap == 0 ? spec.color : over), style: StrokeStyle(lineWidth: thickness, lineCap: style == .fitnessMatch ? .round : .butt))
                    .padding(thickness / 2)
            }
            if style == .fitnessMatch { RingTip(progress: progress, thickness: thickness, color: progress > 1 ? over : spec.color, glyph: glyphs == .symbols ? spec.glyph : nil) }
        }
    }

    /// Darker at the start of a lap, brighter toward its end.
    private func gradient(_ c: Color) -> AngularGradient {
        // opaque: the start is the colour darkened, never see-through, so a second lap doesn't blend with the first lap under it
        AngularGradient(stops: [.init(color: c.mix(with: .black, by: 0.32), location: 0), .init(color: c, location: 0.88), .init(color: c, location: 1)],
                        center: .center, startAngle: .degrees(-90), endAngle: .degrees(270))
    }
}

/// One lap of a ring: sweeps from 12 o'clock for the part of `progress` that falls in this lap (progress 1.4: lap 0 is full, lap 1 is 40%).
private struct LapArc: Shape {
    var progress: Double
    let lap: Int
    var animatableData: Double { get { progress } set { progress = newValue } }
    func path(in r: CGRect) -> Path {
        let sweep = min(1, max(0, progress - Double(lap)))
        var p = Path()
        guard sweep > 0.0005 else { return p }
        p.addArc(center: CGPoint(x: r.midX, y: r.midY), radius: min(r.width, r.height) / 2, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * sweep), clockwise: false)
        return p
    }
}

/// The leading end: a ring-coloured disc carrying the glyph and a soft shadow, so a second lap reads as lying over the first.
/// It is `Animatable`, so it travels with the animated arc frame by frame.
private struct RingTip: View, Animatable {
    var progress: Double
    let thickness: CGFloat
    let color: Color
    let glyph: String?
    nonisolated var animatableData: Double { get { progress } set { progress = newValue } }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height), r = (d - thickness) / 2
            let a = Angle.degrees(360 * progress - 90)
            let x = d / 2 + r * CGFloat(cos(a.radians)), y = d / 2 + r * CGFloat(sin(a.radians))
            let lifted = progress > 0.02
            ZStack {
                if lifted {
                    Circle().fill(color).frame(width: thickness, height: thickness)
                        .shadow(color: .black.opacity(progress > 1 ? 0.55 : 0.32), radius: thickness * (progress > 1 ? 0.30 : 0.2),
                                x: CGFloat(-sin(a.radians)) * (progress > 1 ? 3 : 1.6), y: CGFloat(cos(a.radians)) * (progress > 1 ? 3 : 1.6))
                }
                if let glyph {
                    Image(systemName: glyph).font(.system(size: thickness * 0.56, weight: .heavy))
                        .foregroundStyle(lifted ? Color.black.opacity(0.72) : color)
                }
            }
            .position(x: x, y: y)
        }
    }
}

/// The tappable band of a ring: its stroke plus half the gap either side, so each ring is its own hit area.
private struct Annulus: Shape {
    let thickness: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        let m = min(r.width, r.height) / 2, c = CGPoint(x: r.midX, y: r.midY)
        p.addArc(center: c, radius: m, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
        p.addArc(center: c, radius: max(0, m - thickness), startAngle: .zero, endAngle: .degrees(360), clockwise: true)
        return p
    }
}

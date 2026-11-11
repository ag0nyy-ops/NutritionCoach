import SwiftUI

/// How the rings look. Change `RingStyle.current` (one line) to switch the whole app.
enum RingStyle {
    /// Thick, round-capped, gradient rings with a shadowed tip, laps over the start past 100%, modelled on the Fitness app's proportions.
    case fitness
    /// Thin, flat, butt-ended rings with gaps; a full ring stays full.
    case flat

    static let current = RingStyle.fitness          // the one-line switch: .fitness or .flat

    /// Stroke width and gap as a share of the cluster's diameter.
    fileprivate var thickness: CGFloat { self == .fitness ? 0.094 : 0.076 }
    fileprivate var gap: CGFloat { self == .fitness ? 0.012 : 0.025 }
    fileprivate var trackOpacity: Double { self == .fitness ? 0.26 : 0.30 }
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

struct RingSpec: Identifiable {
    let id: String
    var fraction: Double
    var color: Color
    /// Colour of the second and later laps (a warning tint for calories); nil = same as `color`.
    var lapColor: Color? = nil
    var glyph: String?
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

    var body: some View {
        let t = size * style.thickness, g = size * style.gap
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.element.id) { index, ring in
                let d = size - CGFloat(index) * (t + g) * 2           // outer diameter of this ring
                SingleRing(spec: ring, thickness: t, style: style, glyphs: glyphs, trackOpacity: style.trackOpacity, index: index, replay: replay)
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What is drawn right now (laps). Every change goes through `withAnimation`, so the drawn value is always animated from the previous one.
    @State private var shown = 0.0
    @State private var visible = false

    private var target: Double { style == .fitness ? min(max(0, spec.fraction), RingMotion.maxLaps) : min(max(0, spec.fraction), 1) }

    var body: some View {
        ZStack {
            Circle().stroke(spec.color.opacity(trackOpacity), lineWidth: thickness).padding(thickness / 2)
            ForEach(0..<Int(RingMotion.maxLaps), id: \.self) { lap in
                LapArc(progress: shown, lap: lap)
                    .stroke(gradient(lap), style: StrokeStyle(lineWidth: thickness, lineCap: style == .fitness ? .round : .butt))
                    .padding(thickness / 2)
            }
            if style == .fitness { RingTip(progress: shown, thickness: thickness, color: tipColor, glyph: glyphs == .symbols ? spec.glyph : nil) }
        }
        .opacity(reduceMotion && !visible ? 0 : 1)
        .onAppear { start() }
        .onChange(of: replay) { _, _ in start() }
        .onChange(of: target) { _, new in update(new) }
    }

    private func lapColor(_ lap: Int) -> Color { lap == 0 ? spec.color : (spec.lapColor ?? spec.color) }
    private var tipColor: Color { lapColor(max(0, Int(min(shown, RingMotion.maxLaps - 0.001)))) }

    private func gradient(_ lap: Int) -> AngularGradient {
        let c = lapColor(lap)
        return AngularGradient(stops: [.init(color: c.opacity(0.58), location: 0), .init(color: c, location: 0.88), .init(color: c, location: 1)],
                               center: .center, startAngle: .degrees(-90), endAngle: .degrees(270))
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

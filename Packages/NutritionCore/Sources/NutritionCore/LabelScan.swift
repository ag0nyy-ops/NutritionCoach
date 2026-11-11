import Foundation
import CoreGraphics

// Live nutrition-label scanning, the pure parts: is this a Nutrition Facts panel, did several frames agree on what it says,
// and when should the camera tell the user to move, hold still or wipe the lens. The camera and Vision live in the app.

// MARK: - Panel detection

public enum NutritionPanel {
    private static let groups: [[String]] = [
        ["nutrition facts", "nutrition information", "nutritional information", "valeurs nutritionnelles", "nährwert"],
        ["calories", "energy", "kcal", "energie"],
        ["total fat", "fat", "lipides", "fett"],
        ["carbohydrate", "carbs", "glucides", "kohlenhydrate"],
        ["protein", "protéines", "eiweiß"],
        ["sodium", "salt", "sel "],
        ["serving size", "servings per", "per serving", "per 100", "pro 100", "par 100"],
    ]
    /// How many different kinds of panel words are visible (0 to 7).
    public static func score(lines: [String]) -> Int {
        let text = lines.joined(separator: "\n").lowercased()
        return groups.filter { g in g.contains { text.contains($0) } }.count
    }
    /// Three kinds of panel words is a panel; the parser then decides whether it can read it.
    public static func isPanel(lines: [String]) -> Bool { score(lines: lines) >= 3 }
}

// MARK: - Rows from scattered text blocks

public enum LabelRows {
    /// Joins text blocks that sit on the same row into one line, top to bottom, left to right. `box`es use a top-left origin (view coordinates).
    public static func lines(_ items: [(text: String, box: CGRect)]) -> [String] {
        var rows: [[(text: String, box: CGRect)]] = []
        for o in items.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let i = rows.firstIndex(where: { abs($0[0].box.midY - o.box.midY) < max(4, o.box.height * 0.5) }) { rows[i].append(o) } else { rows.append([o]) }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}

// MARK: - Several frames must agree

/// Feeds on one parsed frame at a time (a few per second) and only says "stable" once calories, protein, carbs and fat each have the
/// same value in enough recent frames. One misread digit in one frame can't get through, and values may arrive across different frames.
public struct LabelStabilizer: Sendable {
    public enum Result: Sendable, Equatable {
        case none
        case progress(Double)
        /// `energyMismatch`: 4 x protein + 4 x carbs + 9 x fat is far from the calories read, so the numbers deserve a second look.
        case stable(ParsedLabel, energyMismatch: Bool)
    }

    public var window = 8
    public var minVotes = 4
    public var minAgreement = 0.7
    private var frames: [ParsedLabel] = []
    public private(set) var progress = 0.0

    public init(window: Int = 8, minVotes: Int = 4, minAgreement: Double = 0.7) { self.window = window; self.minVotes = minVotes; self.minAgreement = minAgreement }

    public mutating func reset() { frames = []; progress = 0 }

    public mutating func add(_ f: ParsedLabel) -> Result {
        guard f.kcal != nil || f.protein != nil || f.carbs != nil || f.fat != nil else { return .none }
        frames.append(f)
        if frames.count > window { frames.removeFirst(frames.count - window) }

        func lead(_ key: KeyPath<ParsedLabel, Double?>) -> (value: Double, votes: Int, seen: Int)? {
            var counts: [Double: Int] = [:], seen = 0
            for fr in frames { if let v = fr[keyPath: key] { counts[(v * 10).rounded() / 10, default: 0] += 1; seen += 1 } }
            guard let top = counts.max(by: { $0.value < $1.value }) else { return nil }
            return (top.key, top.value, seen)
        }
        let keys: [KeyPath<ParsedLabel, Double?>] = [\.kcal, \.protein, \.carbs, \.fat]
        let leads = keys.map(lead)
        progress = leads.map { l in l.map { min(1, Double($0.votes) / Double(minVotes)) * (Double($0.votes) / Double($0.seen) >= minAgreement ? 1 : 0.5) } ?? 0 }.reduce(0, +) / 4
        guard leads.allSatisfy({ $0 != nil && $0!.votes >= minVotes && Double($0!.votes) / Double($0!.seen) >= minAgreement }) else { return .progress(progress) }

        var out = ParsedLabel()
        out.kcal = leads[0]!.value; out.protein = leads[1]!.value; out.carbs = leads[2]!.value; out.fat = leads[3]!.value
        if let s = lead(\.servingGrams), s.votes >= minVotes, Double(s.votes) / Double(s.seen) >= minAgreement { out.servingGrams = s.value }
        out.basis = mode(frames.map(\.basis)) ?? .perServing
        out.servingText = frames.reversed().compactMap(\.servingText).first
        for (key, set) in [(\ParsedLabel.fiber, \ParsedLabel.fiber), (\.sugar, \.sugar), (\.sodiumMg, \.sodiumMg), (\.servingsPerContainer, \.servingsPerContainer)] as [(KeyPath<ParsedLabel, Double?>, WritableKeyPath<ParsedLabel, Double?>)] {
            if let l = lead(key), l.votes >= 2 { out[keyPath: set] = l.value }
        }
        let fromMacros = 4 * out.protein! + 4 * out.carbs! + 9 * out.fat!
        let mismatch = abs(fromMacros - out.kcal!) > max(30, 0.3 * out.kcal!)
        progress = 1
        return .stable(out, energyMismatch: mismatch)
    }

    private func mode<T: Hashable>(_ xs: [T]) -> T? {
        Dictionary(grouping: xs, by: { $0 }).max { $0.value.count < $1.value.count }?.key
    }
}

// MARK: - When to say something

public enum ScanHint: String, Sendable, Equatable {
    case moveBack, moveCloser, holdSteady, wipeLens
    public var text: String {
        switch self {
        case .moveBack: "Move back a little"
        case .moveCloser: "Move a little closer"
        case .holdSteady: "Hold steady"
        case .wipeLens: "Wipe the camera lens"
        }
    }
    public var symbol: String {
        switch self {
        case .moveBack: "arrow.down.right.and.arrow.up.left"
        case .moveCloser: "arrow.up.left.and.arrow.down.right"
        case .holdSteady: "hand.raised"
        case .wipeLens: "camera.macro"
        }
    }
}

public struct ScanSignals: Sendable {
    public enum Smudge: Sendable { case unsupported, unknown, clean, smudged }
    public var time: TimeInterval
    public var itemCount: Int
    public var panelScore: Int
    /// Share of the view the recognised text covers, 0 to 1.
    public var coverage: Double
    /// How far the text moves between samples, as a share of the view per second.
    public var motion: Double
    public var adjustingFocus: Bool
    public var lensNearLimit: Bool
    public var smudge: Smudge
    /// New information arrived since the last sample (more of the panel read, progress toward a stable reading).
    public var progressed: Bool
    public init(time: TimeInterval, itemCount: Int, panelScore: Int, coverage: Double, motion: Double, adjustingFocus: Bool, lensNearLimit: Bool, smudge: Smudge, progressed: Bool) {
        self.time = time; self.itemCount = itemCount; self.panelScore = panelScore; self.coverage = coverage; self.motion = motion
        self.adjustingFocus = adjustingFocus; self.lensNearLimit = lensNearLimit; self.smudge = smudge; self.progressed = progressed
    }
}

/// A quiet coach: nothing until scanning has stalled for 5 seconds, then at most one hint, only once its reason has held for 1.5 seconds,
/// kept on screen at least 4 seconds so shaky frames can't make it blink, hidden as soon as scanning makes progress, and never
/// repeated for 20 seconds after you dismiss it.
public struct ScanCoach: Sendable {
    public var stallAfter = 5.0
    public var persistence = 1.5
    public var minimumShown = 4.0
    public var snooze = 20.0
    public private(set) var hint: ScanHint?
    private var lastProgress = 0.0
    private var candidate: ScanHint?
    private var candidateSince = 0.0
    private var shownSince = 0.0
    private var snoozedUntil: [ScanHint: Double] = [:]
    private var focusTrouble = 0.0, lastTime = 0.0

    public init() {}

    public mutating func reset(at t: TimeInterval) { lastProgress = t; hint = nil; candidate = nil; focusTrouble = 0; lastTime = t }

    public mutating func dismiss(at t: TimeInterval) {
        if let h = hint { snoozedUntil[h] = t + snooze }
        hint = nil; candidate = nil; lastProgress = t
    }

    public mutating func update(_ s: ScanSignals) {
        let dt = max(0, s.time - lastTime); lastTime = s.time
        focusTrouble = s.adjustingFocus || s.lensNearLimit ? focusTrouble + dt : max(0, focusTrouble - dt * 2)
        if s.progressed { lastProgress = s.time; hint = nil; candidate = nil; return }
        guard s.time - lastProgress >= stallAfter else { return }

        var want: ScanHint?
        if s.smudge == .smudged { want = .wipeLens }
        else if s.coverage > 0.85 || focusTrouble > 2.5 { want = .moveBack }
        else if s.itemCount < 2 { want = s.smudge == .clean ? .moveBack : .wipeLens }
        else if s.motion > 0.25 { want = .holdSteady }
        else if s.panelScore >= 2, s.coverage < 0.12 { want = .moveCloser }
        if let w = want, let until = snoozedUntil[w], s.time < until { want = nil }

        if want != candidate { candidate = want; candidateSince = s.time }
        if let h = hint {
            // keep what is shown for a minimum time; switch only to a reason that has itself held
            if s.time - shownSince >= minimumShown, let c = candidate, c != h, s.time - candidateSince >= persistence { hint = c; shownSince = s.time }
            else if s.time - shownSince >= minimumShown, candidate == nil, s.time - candidateSince >= persistence { hint = nil }
        } else if let c = candidate, s.time - candidateSince >= persistence { hint = c; shownSince = s.time }
    }
}

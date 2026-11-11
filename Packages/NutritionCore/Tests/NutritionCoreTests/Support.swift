import Foundation
@testable import NutritionCore

let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Chicago")!
    c.locale = Locale(identifier: "en_US")
    return c
}()
let start = cal.date(from: DateComponents(year: 2026, month: 9, day: 28))!
func day(_ i: Int, hour: Int = 7) -> Date {
    cal.date(byAdding: .hour, value: hour, to: cal.date(byAdding: .day, value: i, to: start)!)!
}

/// Deterministic generator so "random" noise is the same every run.
struct SeededRNG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s }
}
func gaussian(_ rng: inout SeededRNG, sd: Double) -> Double {
    let u1 = Double.random(in: 1e-9..<1, using: &rng), u2 = Double.random(in: 0..<1, using: &rng)
    return sd * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
}

/// 100 days of a true 0.5 lb/wk loss from 90 kg with N(0, 0.6 kg) noise.
let trueKgPerDay = -0.5 * WeightUnit.kgPerLb / 7
func truth(_ i: Int) -> Double { 90 + trueKgPerDay * Double(i) }
func noisySeries(spikeDay: Int? = nil, spike: Double = 2.5, gap: Range<Int>? = nil, seed: UInt64 = 42) -> [WeighIn] {
    var rng = SeededRNG(s: seed)
    return (0..<100).compactMap { i in
        let noise = gaussian(&rng, sd: 0.6)          // always draw, so series differ only where intended
        if let gap, gap.contains(i) { return nil }
        return WeighIn(date: day(i), kg: truth(i) + noise + (i == spikeDay ? spike : 0))
    }
}

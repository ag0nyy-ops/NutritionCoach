import Foundation
@testable import HealthSyncCore

// Fixed dates and a fixed calendar, no Date.now, so the tests read the same on any machine and in any time zone.

let chicago: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Chicago")!
    return c
}()

/// Wed Nov 25 2026, 00:00 in Chicago.
let day0 = chicago.date(from: DateComponents(year: 2026, month: 11, day: 25))!

func at(_ hour: Double, day: Int = 0) -> Date {
    day0.addingTimeInterval(Double(day) * 86_400 + hour * 3600)
}

let liquidSource = SampleSource(bundleID: "com.jay.Liquid", name: "Liquid")
let nutritionSource = SampleSource(bundleID: "com.jay.NutritionCoach", name: "NutritionCoach")
let workoutSource = SampleSource(bundleID: "com.jay.Overload", name: "Overload")
let alarmSource = SampleSource(bundleID: "com.jay.SmartAlarm", name: "Smart Alarm")
let watchSource = SampleSource(bundleID: "com.apple.health.8A1B", name: "Jay's Apple Watch")
let phoneSource = SampleSource(bundleID: "com.apple.health.33C0", name: "Jay's iPhone")
let fitnessPal = SampleSource(bundleID: "com.myfitnesspal.mfp", name: "MyFitnessPal")
let scale = SampleSource(bundleID: "com.withings.wiScaleNG", name: "Withings")

func source(for app: HealthApp) -> SampleSource {
    switch app {
    case .nutrition: nutritionSource
    case .liquid: liquidSource
    case .workout: workoutSource
    case .alarm: alarmSource
    }
}

/// A client for `app` over a fresh mock that already granted the app's standard write access.
func makeClient(_ app: HealthApp, denied: Set<HealthDataType> = [], available: Bool = true) -> (HealthClient, MockHealthStore) {
    let store = MockHealthStore(ownSource: source(for: app), available: available, deniedWrites: denied)
    let client = HealthClient(app: app, backend: store)
    store.grantAll(client.access.share)
    return (client, store)
}

/// A food entry another app wrote, the way HealthSync tags it.
func taggedFood(_ app: HealthApp, name: String, at date: Date, _ amounts: [HealthQuantity: Double], id: UUID = UUID()) -> FoodSample {
    let meta = SourceTag.metadata(app: app, entryID: id.uuidString, extra: [HealthSyncKey.foodName: name])
    return FoodSample(start: date, metadata: meta, members: amounts.map { QuantitySample(quantity: $0.key, value: $0.value, start: date, metadata: meta) })
}

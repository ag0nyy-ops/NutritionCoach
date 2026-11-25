# HealthSync

One shared way for the four health apps (**Nutrition** / NutritionCoach, **Liquid**, **Workout**, **Smart Alarm**) to read and write Apple Health. Same permission setup, same types, same tags on everything written, same rules for not counting anything twice. It sits next to the design kit (`../HEALTH_APPS.md`, `Packages/HealthDesign`): HealthDesign makes the apps look alike, HealthSync makes them share data alike.

> **Not compiled yet.** It was written without a Swift toolchain. Before any app uses it, run the Mac checks at the bottom.

## What's in it

| Module | What | Needs |
|---|---|---|
| `HealthSyncCore` | Types (`HealthQuantity`, `DietaryEntry`, `WorkoutRecord`, `SleepSegment`...), `HealthClient` (all the logic), source tags, de-duplication, sleep merging, `MockHealthStore` | Foundation only. `swift test` runs on any Mac. |
| `HealthSync` | `HealthKitBackend` (the real store), `HealthClient.live(app:)`, `HealthBackgroundObserver`. Re-exports `HealthSyncCore`, so apps only `import HealthSync`. | HealthKit |

```
HealthSync/
  Package.swift
  Sources/HealthSyncCore/   HealthQuantity, HealthApp (+ HealthAccess), Records, SourceTag, Dedupe, HealthBackend, HealthClient, MockHealthStore
  Sources/HealthSync/       HealthKitBackend, BackgroundObserver
  Tests/HealthSyncCoreTests/   logic tests on the mock
  Tests/HealthSyncTests/       every type and unit checked against real HealthKit (Mac only)
```

## Using it

```swift
import HealthSync

// once, at launch
let health = HealthClient.live(app: .liquid)

// when the user turns Health on (not at first launch)
try await health.requestAuthorization()

// write: one food or drink entry, saved as a Health "food" entry. Re-logging the same id replaces it.
try await health.log(DietaryEntry(id: pour.id, name: "Celsius", date: pour.date,
                                  amounts: [.water: 355, .caffeine: 200, .dietaryEnergy: 10]))
try await health.removeEntry(id: pour.id)

// read
let water = try await health.dietaryTotal(.water, on: .now)              // every app, each entry once
let doses = try await health.caffeineDoses(since: sixHoursAgo)          // other apps only (default)
let kg = try await health.latestBodyMass()?.value
let night = try await health.lastNight()                                 // phone + watch merged
try await health.save(WorkoutRecord(kind: .traditionalStrength, start: s, end: e, title: "Push + upper"))

// tests and previews
let mock = MockHealthStore(ownSource: SampleSource(bundleID: "com.jay.Liquid", name: "Liquid"))
let preview = HealthClient(app: .liquid, backend: mock)
mock.grantAll(preview.access.share)
```

Everything is safe to call when Health isn't there (iPad, Mac, simulator without Health): writes are skipped and reads come back empty. A denied read also just comes back empty, because HealthKit never says a read was denied. Don't show an error for it.

## Tags and de-duplication

Every sample HealthSync writes carries:

| Metadata key | Value |
|---|---|
| `HealthSyncApp` | `nutrition`, `liquid`, `workout` or `alarm` |
| `HealthSyncEntryID` | the app's own ID for the entry (UUID string). All samples of one entry share it. |
| the app's older key (`NutritionCoachEntryID`, `LiquidEntryID`, `WorkoutEntryID`, `SmartAlarmEntryID`) | same ID, so data already in Health and the apps' current import filters keep matching |
| `HKMetadataKeyFoodType` | the food or drink name (food entries only), what the Health app shows |

Rules, all in `HealthClient` and `Dedupe`, and covered by tests:

1. **Re-saving replaces.** `log`, `saveBodyMass`, `save(workout)` and `saveSleep` delete the earlier copy with the same ID first (the same delete-then-save both apps use today). `removeEntry` also finds entries written before HealthSync, by the older key.
2. **One entry counts once.** Reads group samples by writer + entry ID. If a crash ever left two copies, each type still counts once.
3. **Untagged writers** (MyFitnessPal, a scale, Apple Watch) group by bundle ID + second, the way NutritionCoach groups imports now. `DietaryReading.legacyImportKey` is that exact key (`"<bundle>|<seconds>"`), the same string NutritionCoach already stores in `LogEntry.healthKey`, so moving the importer over doesn't import anything twice.
4. **Who wrote it** (`HealthOrigin`): the `HealthSyncApp` tag, else an app's older key, else a known bundle ID (`HealthApp.knownBundleIDs`, so the workout app's older untagged workouts still count as its own), else `.other(source)`.
5. **Pick sources per read** with `SourceFilter`: `.all`, `.excludingOwn` (imports), `.excluding([...])`, `.only([...])`, `.outsideApps`.
6. **Activity totals** (`activeEnergy`, steps, exercise minutes) with `.all` use HealthKit's own statistics sum, which merges iPhone and Watch. Other filters sum samples, which can't merge devices, so keep `.all` for activity.
7. **Sleep** (`SleepMath.summary`): time asleep is the union of every source's asleep samples (iPhone + Watch never double count). Core/deep/REM come from the one source that staged the most, never two trackers added together. Under 30 minutes asleep isn't a night (same cut-off the workout app uses). "Last night" is 6 pm the evening before up to noon.

Cross-app effect worth knowing: Liquid's drinks are tagged `LiquidEntryID`, not `NutritionCoachEntryID`, so NutritionCoach's importer still pulls in drinks that carry calories (a shake, a soda), as it does now. Water and black coffee have no calories and stay out of the food log.

## What each app reads and writes

`HealthAccess.standard(for:)` holds these lists. The permission sheet shows exactly them, so trim or extend per app and keep the Info.plist purpose strings in step (App Review 5.1.1).

| | Nutrition | Liquid | Workout | Smart Alarm |
|---|---|---|---|---|
| **Writes** | food entries: energy, protein, carbs, fat, saturated fat, fiber, sugar, cholesterol, sodium, potassium, magnesium, water, caffeine (+ every micronutrient it lists, see below); body mass (weigh-ins) | drink entries: water, caffeine, sugar, sodium, potassium, magnesium, protein, energy | workouts (strength and others); body mass (typed weigh-ins); active energy only when measured by a Watch session | workout type only, for the overnight session that is discarded and never saved |
| **Reads** | all of its dietary types (imports from other apps); body mass, body fat, lean mass, height; steps, active energy, basal energy | body mass, exercise minutes (hydration goal); caffeine and water from other apps | workouts, sleep, heart rate, resting heart rate, HRV, steps, active energy, body mass, height | sleep (morning summary, detector check), heart rate |
| **Main calls** | `log`, `removeEntry`, `dietaryEntries(sources: .excludingOwn)`, `saveBodyMass`, `bodyMass(in:)`, `activeEnergy`, `total(.steps)` | `log`, `removeEntry`, `latestBodyMass`, `total(.exerciseTime)`, `caffeineDoses`, `dietaryTotal(.water)` | `save(workout)`, `lastNight`, `daily(.heartRateVariability)`, `daily(.restingHeartRate)`, `latestBodyMass`, `workouts(in:)` | `requestAuthorization`, `lastNight`, `sleepSamples` |
| **Background delivery** | body mass (new scale weigh-ins) | none needed | sleep, workouts (refresh recovery) | none (it reads in the morning, in the foreground) |
| **Stays in the app** | `HKActivityRingView` card, date of birth / sex | | | `HKWorkoutSession` + `HKLiveWorkoutBuilder` overnight, `startWatchApp`, `discardWorkout()` |

Live workout sessions stay in the apps on purpose: they're Watch-side, stateful and specific to each app. HealthSync covers saving the finished result and reading it back.

## Adding it to an app

The same three steps everywhere, then the app-specific swap.

1. Copy this whole folder into the app repo as `Packages/HealthSync` (same as HealthDesign).
2. In `project.yml`:
   ```yaml
   packages:
     HealthSync:
       path: Packages/HealthSync
   targets:
     <App>:
       dependencies:
         - package: HealthSync
   ```
   For the Watch target in Smart Alarm, add the same `- package: HealthSync` line. Widgets don't get it (they read the App Group, never HealthKit).
3. Make one `HealthClient.live(app: ...)` at launch and pass it down (environment or a shared model). Delete the app's own `HKHealthStore` wrapper once its calls are moved.

### NutritionCoach (`app: .nutrition`)
- Access: NutritionCoach writes every nutrient its panel lists. Build the extra types from `Nutrient.healthKitName`:
  `HealthQuantity(healthKitName: name, unit: .gram / .milligram / .microgram)`, and pass `HealthAccess.standard(for: .nutrition).union(HealthAccess(share: extra, read: extra))` as `access:`.
- `HealthNutrition.write(e)` → `health.log(DietaryEntry(id: e.id, name: e.name, date: e.date, amounts: ...))` with kcal, macros and the panel values. `HealthNutrition.remove(id:)` → `health.removeEntry(id:)`. Keep the `healthNutritionWrite` setting check in the app.
- Importer (`HealthImportModel.run`): per month, `health.dietaryEntries(in: month, sources: .excludingOwn)`. Skip readings with `kcalOrEstimate == 0`, and keep `log.healthKey = reading.legacyImportKey` so nothing already imported comes in again.
- `HealthWeightStore.save/delete/samples` → `saveBodyMass(kg:at:)` (store the returned ID where `healthKitUUID` is now), `removeBodyMass(id:)`, `bodyMass(in:)`. `activity(on:)` → `total(.steps, in: day)`, `activeEnergy(in: day)`, `total(.basalEnergy, in: day)`.
- Weigh-ins saved before HealthSync have no entry ID. Leave the old uuid-based delete in place for those, or let them be.

### Liquid (`app: .liquid`)
- `HealthBridge.write(d)` → `health.log(DietaryEntry(id: d.id, name: d.name, date: d.date, amounts: [.water: n.waterML, .caffeine: n.caffeineMg, .sugar: n.sugarG, .sodium: n.sodiumMg, .potassium: n.potassiumMg, .magnesium: n.magnesiumMg, .protein: n.proteinG, .dietaryEnergy: n.kcal]))`. `remove(id:)` → `removeEntry(id:)`.
- `latestWeightKg()` → `latestBodyMass()?.value`. `exerciseMinutes(on:)` → `total(.exerciseTime, in: DayMath.day(containing: day))`. `caffeineFromOtherApps(since:)` → `caffeineDoses(since:)` mapped to `CaffeineDose(date: $0.start, mg: $0.value)`.
- The standard set adds `water` to reads (so the Today total can include water other apps logged). Drop it if that isn't wanted.

### Workout (`app: .workout`)
- `HealthService.snapshot()` → `lastNight()?.asleepHours`, `daily(.heartRateVariability, days: 31, endingOn: .now)`, `daily(.restingHeartRate, days: 31, endingOn: .now)`, split today vs history like it does now.
- `saveWorkout(start:end:)` → `save(WorkoutRecord(id: session.id, kind: .traditionalStrength, start: start, end: end, title: dayName))`. Use the session's own ID, so finishing it twice doesn't make two workouts.
- `latestBodyMassKg()` → `latestBodyMass()?.value`.
- The standard set is the "proposed set" from `workout-app/appstore/04-healthkit-setup.md`. The current Info.plist only mentions sleep, resting HR, HRV and weight, so either trim the access to that or update the purpose strings to match.
- Background delivery for sleep and workouts: `HealthBackgroundObserver.shared.start(client: health, types: [.sleep, .workout]) { _ in await recovery.refresh() }` in the App init, plus the Background Delivery tick in the HealthKit capability.

### Smart Alarm (`app: .alarm`)
- `requestHealth()` / `requestPermissions()` → `health.requestAuthorization()` (phone and watch each make their own client; same app identity).
- Morning summary: `lastNight()` for asleep time and stages; `sleepSamples(in:)` to check what stage the detector's trigger minute fell in.
- The overnight `HKWorkoutSession` stays in the watch app. If the alarm should later log its own in-bed record, add `.sleep` to `share` and call `saveSleep(_:id:)`.

## Free personal team

- HealthKit (read and write) signs on a free team. Nothing here needs push, iCloud, IAP or clinical records.
- Background delivery uses `com.apple.developer.healthkit.background-delivery`, which comes with the HealthKit capability. It should sign on a free team. Check it does (Mac step 4). If it doesn't, everything else still works: `changes(of:)` keeps updating while the app is open.
- No HealthKit data goes to iCloud, a server or analytics (5.1.3). The package has no networking.
- Bundle IDs: if an app gets a new bundle ID, add it to `HealthApp.knownBundleIDs` and keep the old one.

## Mac checks (not done yet)

Nothing here has been built. In order:

1. `cd HealthSync && swift test`. Runs the core logic tests on the mock, and `HealthSyncTests`, which checks every `HealthQuantity` identifier is a real HealthKit type, every unit is compatible with it, the cumulative flags match HealthKit, sleep stage values match `HKCategoryValueSleepAnalysis`, and workout kinds round-trip.
2. Fix any compile errors. Most likely spots: `Mutex` closures in `MockHealthStore`, the task group in `HealthClient.dietaryEntries`, `HKSampleQueryDescriptor` / `HKStatisticsQueryDescriptor` signatures and the `nonisolated(unsafe)` captures in `HealthKitBackend` and `HealthBackgroundObserver`.
3. Add it to Liquid first (smallest swap), build to the iPhone and log a drink. The Health app should show one food entry named after the drink. The Health app doesn't show metadata, so print `health.dietaryEntries(in:)` once in a debug build and check the entry's `origin` is `.app(.liquid)`. Edit the drink, then delete it, and check the old copy is gone each time.
4. Tick Background Delivery in the workout app's HealthKit capability and confirm Xcode signs it with the free team.
5. On device: log a shake in Liquid, then run NutritionCoach's import and check it comes in once, and a second import doesn't add it again.

## Known limits

- Delete-then-save isn't atomic. A crash in between loses that one entry's Health copy until the app saves it again (the app's own record is untouched). Reads already ignore a leftover duplicate.
- `MockHealthStore.statisticsSum` adds all sources, it doesn't merge iPhone and Watch the way HealthKit does.
- HealthKit's sync identifier (`HKMetadataKeySyncIdentifier`) isn't used: delete-then-save is what both apps already rely on, and mixing the two can make a re-save silently ignored.

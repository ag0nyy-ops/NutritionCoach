> **License:** source-available, view and learn only. Not open source. See [LICENSE](LICENSE) before cloning, forking or using this code.

# NutritionCoach

<img src="App/Assets.xcassets/AppIcon.appiconset/icon.png" alt="NutritionCoach app icon" width="96" align="right">

A calorie and macro tracker for iPhone that coaches your targets from your own data. Log food, weigh in, and every week it works out what you actually burn and suggests new targets to hit your goal.

It shows up on the home screen as **Nutrition**, and it's one of a small set of my own Apple Health apps that share one look.

## Screenshots

Coming soon.

## Features

**Logging food**
- One search over a bundled, offline food index: USDA generic foods, branded foods and chain restaurant menus, plus foods and recipes you made
- Live online lookups from USDA FoodData Central and Open Food Facts when the offline index doesn't have it
- Barcode scanning and nutrition label scanning with the camera, or from a photo
- Describe a meal in plain words, or snap a photo of it, and get it broken into foods (Apple Intelligence where the phone supports it, Vision otherwise)
- Recipes, custom foods, quick add, alternate servings, and a nutrient panel with micronutrients
- Restaurant items without a barcode: pick the chain, the menu category, then the item

**Coaching**
- Trend weight that smooths out daily water swings
- Adaptive expenditure: your real daily burn, estimated from what you logged and how your weight moved over the last 28 days, with a confidence level
- Goals to lose, maintain or gain, with a rate, phases, and calories that can be higher on training days
- A weekly check-in that proposes new targets. It only ever proposes: you accept, tweak or skip
- Safety floors: it never suggests calories below max(1,200, your estimated BMR), and caps how fast a cut or bulk can go

**Summary and Health**
- A customizable Summary of cards: calorie and macro rings, Activity rings, trend weight, energy balance, body fat, lean mass, and steps and energy
- Apple Health sync: imports weigh-ins and nutrition history, and saves the weigh-ins and food you log back to Health
- Home screen widgets: Calories & Macros, Trend Weight, Energy Balance, Body Composition, Weight & Body
- Weigh-in reminders
- Backup to JSON, food log export to CSV, and a merge-only import that never overwrites what's already there

Your data stays on the phone. It's stored with SwiftData in an App Group container shared with the widgets, with no iCloud sync and no account.

## Design

NutritionCoach shares one look with the other health apps (workout, liquid tracker, smart alarm). The tokens and components live in the local package `Packages/HealthDesign`, and the rules behind them are in [Packages/HealthDesign/HEALTH_APPS.md](Packages/HealthDesign/HEALTH_APPS.md). The app sets its accent once at the root with `.healthAccent(.nutrition)`.

## Tech stack

- **UI:** SwiftUI, Swift Charts, WidgetKit (with App Intents for configurable widgets)
- **Data:** SwiftData for your log, SQLite3 for the read-only bundled food index
- **Health:** HealthKit and HealthKitUI
- **Scanning:** VisionKit (`DataScannerViewController`), Vision (barcode detection and text recognition), AVFoundation, PhotosUI
- **On-device AI:** Foundation Models for meal descriptions and photos, on devices with Apple Intelligence
- **Other:** UserNotifications for reminders, Swift 6 language mode, XcodeGen for the project file

The code is split into:

| Folder | What's in it |
|---|---|
| `App/` | The SwiftUI app: Summary, Food and Plan tabs, settings, scanning |
| `Widgets/` | The WidgetKit extension |
| `Packages/NutritionCore` | Pure Swift with no Apple framework dependencies: trend weight, expenditure, targets, check-ins, food search ranking, serving parsing. Unit tested |
| `Packages/NutritionKit` | SwiftData models, the HealthKit bridge, food APIs, label OCR, backup |
| `UITests/` | XCUITest suites, including an accessibility audit |
| `tools/` | The food data builder, the icon generator and simulator scripts |
| `design/` | HTML mockups of each screen |

## Building

You need:
- Xcode with the iOS 27 SDK
- An iPhone on iOS 27 or later (HealthKit and the camera features need a real device; the simulator runs most of the app)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

Steps:

1. Optional: copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` and paste in a free [api.data.gov](https://api.data.gov/signup/) key for USDA lookups. Without one the app falls back to USDA's shared `DEMO_KEY`, which is heavily rate limited. `Secrets.xcconfig` is git-ignored.
2. In `project.yml`, set `DEVELOPMENT_TEAM` to your own team, and change `bundleIdPrefix`, the bundle identifiers and the App Group `group.com.jay.NutritionCoach` to ones your team can use.
3. Generate the project and open it:
   ```sh
   xcodegen generate
   open NutritionCoach.xcodeproj
   ```
4. Pick the `NutritionCoach` scheme and run it on your phone.

Unit tests for the core math run with just the Swift 6.2 toolchain:

```sh
cd Packages/NutritionCore && swift test
```

`Packages/NutritionKit` needs Xcode for its tests (SwiftData macros). The UI tests run from the `NutritionCoach` scheme; `tools/sim/uitests.sh` runs them one suite at a time from a clean store, after you put your own simulator's id in it.

### Mac app

`Mac/` is a small macOS companion: today's log, food search, the scanner (barcodes and nutrition labels through the Mac's camera), quick add, weight, and sync with the iPhone. It has its own project file so the iPhone project stays untouched:

```sh
xcodegen generate --spec NutritionMac.yml
open NutritionMac.xcodeproj
```

Run the `NutritionMac` scheme. It signs to run locally, so it needs no team and no App ID. HealthKit doesn't exist on macOS; the iPhone writes everything the Mac logs to Apple Health after a sync.

Sync runs over the local network (`Packages/PeerSync`, see its README): open the iPhone app on the same Wi-Fi, go to Settings > Mac > Pair a Mac, and type the code into the Mac app's iPhone Sync screen. After that the two sync whenever the iPhone app is open.

## Food data

The bundled index (`App/Resources/foods.sqlite`) is built from `tools/data/foods.bin`, which `tools/data/build_foods.py` makes from bulk downloads kept outside the repo:

```sh
python3 tools/data/build_foods.py <downloads folder> [--menustat <menustat.csv>] [--chains data/chains]
(cd Packages/NutritionCore && BUILD_INDEX=1 swift test --filter test_buildBundledIndex)
```

Packaged groceries and barcodes come from a second, larger database, `grocery.sqlite` (USDA Branded Foods plus Open Food Facts), built by
`tools/fooddb/build_grocery.py`. See [tools/fooddb/README.md](tools/fooddb/README.md). It is searched offline first, before any network lookup.

Restaurant menus come from each chain's own published nutrition (`data/chains`, one file per chain, sources in `data/chains/COVERAGE.md`). They replace MenuStat's 2018 rows for every chain they cover; MenuStat stays for the rest, and for McDonald's, Starbucks and Wendy's, whose files list only one size per item so far. To refresh just the menus without the downloads: `python3 tools/data/build_foods.py --chains-existing data/chains`, then the index step above.

## Third-party data

The bundled food database is built from data that is not covered by [LICENSE](LICENSE):

- USDA FoodData Central (public domain, CC0 1.0)
- MenuStat, NYC Department of Health and Mental Hygiene, via NYC Open Data
- Nutrition facts published by each restaurant chain (`data/chains`)

- Open Food Facts (https://openfoodfacts.org), in the grocery database `grocery.sqlite` and in online lookups. The database is
  available under the Open Database License (ODbL 1.0) and its contents under the Database Contents License (DbCL 1.0). The grocery
  database is a derivative database under ODbL; `tools/fooddb` rebuilds it from the public sources.

## License

Source-available, view and learn only. You can read the code, and clone and build it to study for your own personal use, but you can't reuse, publish or redistribute it. The full terms are in [LICENSE](LICENSE).

# Health apps design kit

One look for the four HealthKit apps: **Nutrition** (NutritionCoach), **Workout**, **Liquid** (water + caffeine tracker) and **Smart Alarm**. Someone who knows one app should feel at home in the others.

The look is Apple Health and Fitness native: system materials, grouped backgrounds, SF Pro with Dynamic Type, SF Symbols, rounded cards and Activity-style rings. Each app has **one accent**. Everything else (metric colors, type, spacing, radii, components, motion, copy) is shared.

This kit replaces `STYLE.md` (the dossier look) for these four apps only. Don't mix them.

The reference implementation is the Swift package `Packages/HealthDesign` in NutritionCoach (module `HealthDesign`). Every app copies that folder as is (or the two files in `Sources/HealthDesign/`) and sets its accent once at the root. Token names below are the exact Swift names.

---

## 1. Setup in each app

```swift
import HealthDesign

WindowGroup {
    RootView()
        .healthAccent(.nutrition)   // .workout, .liquid or .alarm in the other apps
}
```

`.healthAccent(_:)` sets the SwiftUI `tint` and the `\.healthAccent` environment value that the buttons, rings and empty states read. Never hard-code an accent color anywhere else.

## 2. Color

### 2.1 App accents (`HealthAccent`)

| Token | App | Fill (sRGB) | Symbol |
|---|---|---|---|
| `HealthAccent.nutrition` | NutritionCoach | 0.13, 0.60, 0.28 (deep green) | `fork.knife` |
| `HealthAccent.workout` | Workout | 0.85, 0.30, 0.05 (deep orange) | `figure.strengthtraining.traditional` |
| `HealthAccent.liquid` | Liquid | 0.00, 0.45, 0.70 (deep cyan) | `drop.fill` |
| `HealthAccent.alarm` | Smart Alarm | 0.40, 0.38, 0.90 (indigo) | `alarm.fill` |

Each fill holds at least 3:1 against white and against the dark card, so it works as a tint in both modes and under a white label. No lime anywhere.

Use the accent for: the tab bar tint, the one primary button on a screen, links, selected states and the app's own ring. Don't use it for data. Data uses the metric palette.

### 2.2 Metric palette (`Theme.Palette`)

Same meaning in every app. A protein number is the same blue in Nutrition and Workout. Each is a light/dark pair: the dark value is the bright system color, and the light value is deeper so it reads as text on white (all pairs are at least 3:1, checked by `HealthDesignTests`).

| Token | Meaning | Light | Dark |
|---|---|---|---|
| `calories` | energy eaten / burned | 0.14, 0.56, 0.26 | 0.188, 0.820, 0.345 |
| `caloriesOver` | past the target | 0.78, 0.44, 0.00 | 1.00, 0.62, 0.08 |
| `protein` | protein | 0.00, 0.42, 0.90 | 0.039, 0.518, 1.00 |
| `carbs` | carbohydrate | 0.69, 0.52, 0.00 | 1.00, 0.839, 0.039 |
| `fat` | fat | 0.86, 0.30, 0.14 | 1.00, 0.40, 0.24 |
| `water` | water | 0.00, 0.50, 0.72 | 0.39, 0.82, 1.00 |
| `caffeine` | caffeine | 0.60, 0.42, 0.24 | 0.80, 0.62, 0.42 |
| `activity` | movement, workouts, steps | 0.85, 0.30, 0.05 | 1.00, 0.45, 0.20 |
| `sleep` | sleep, alarm windows | 0.35, 0.34, 0.84 | 0.55, 0.54, 1.00 |
| `recoveryLow` | needs rest (red) | 0.84, 0.17, 0.13 | 1.00, 0.27, 0.23 |
| `recoveryStrained` | strained (orange) | 0.80, 0.40, 0.00 | 1.00, 0.62, 0.04 |
| `recoveryModerate` | moderate (yellow) | 0.66, 0.50, 0.00 | 1.00, 0.84, 0.04 |
| `recoveryReady` | ready (green) | 0.14, 0.56, 0.26 | 0.188, 0.820, 0.345 |

`Theme.Palette.recovery(_ state: RecoveryState)` maps `.low / .strained / .moderate / .ready` to the four recovery colors. The raw pairs live in `Theme.Swatch` (pure numbers, usable from widgets, watch and tests).

Color never carries meaning alone. A recovery state always has a word next to it ("Ready", "Strained"), and a macro always has its letter or name.

### 2.3 Surfaces (`Theme.Surface`)

| Token | iOS value | Use |
|---|---|---|
| `page` | `systemGroupedBackground` | screen background (true black in dark mode) |
| `card` | `secondarySystemGroupedBackground` | cards and list rows |
| `inset` | `tertiarySystemGroupedBackground` | a well inside a card |
| `fill` | `tertiarySystemFill` | inputs, chips, steppers |
| `separator` | `separator` | hairlines |

Floating things (bars over content, the scanner panel, overlays) use a system material: `.regularMaterial`, or Liquid Glass (`.glassEffect()`, `.buttonStyle(.glass)`) on iOS 26+. Never a custom blur or a hand-picked translucent color.

Text uses the system hierarchy only: `.primary`, `.secondary`, `.tertiary`. No gray hex values.

### 2.4 Light and dark

Both modes are first class. Dark mode is the Fitness look: black page, `#1C1C1E` cards, bright metric colors. Light mode is the Health look: light gray page, white cards, deeper metric colors. Everything above adapts on its own. The one deliberate exception is the Activity-style ring card, which may stay on black in both modes (Fitness does this).

## 3. Type (`Theme.Typography`)

SF Pro through Dynamic Type text styles only, so every size scales with the user's setting. Numbers use SF Pro Rounded, the Fitness and Health signature, with monospaced digits so they don't jitter while counting.

| Token | Definition | Use |
|---|---|---|
| `metricHero` | `.system(.largeTitle, design: .rounded, weight: .bold)` | the one big number on a screen |
| `metricLarge` | `.system(.title, design: .rounded, weight: .semibold)` | card hero number |
| `metric` | `.system(.title2, design: .rounded, weight: .semibold)` | standard card number |
| `metricMedium` | `.system(.title3, design: .rounded, weight: .semibold)` | secondary numbers, tiles |
| `metricSmall` | `.system(.body, design: .rounded, weight: .semibold)` | numbers in rows |
| `unit` | `.system(.subheadline, design: .rounded, weight: .medium)` | "kcal", "g", "ml" next to a number, in `.secondary` |
| `sectionTitle` | `.title2.weight(.bold)` | section headers on a page ("Today", "Highlights") |
| `cardTitle` | `.headline` | card and sheet titles |
| `category` | `.subheadline.weight(.semibold)` | card eyebrow: symbol + name in the metric color |
| `body` | `.body` | text |
| `rowLabel` | `.body` | list row labels |
| `detail` | `.subheadline` | supporting text |
| `footnote` | `.footnote` | timestamps, sources, hints |
| `caption` | `.caption` | chart axes, tiny labels |

Helper: `Text(...).metricValue(_ font: Font = Theme.Typography.metric)` applies the font, `.monospacedDigit()` and the numeric content transition (digits roll instead of cross-fading).

Rules: navigation titles are system large titles (`.navigationBarTitleDisplayMode(.large)` on top-level tabs, `.inline` on pushed screens). Don't set fixed point sizes, except inside rings, which scale with the ring. Layouts must survive accessibility sizes: stack horizontally laid-out stats vertically when `dynamicTypeSize.isAccessibilitySize`.

## 4. Spacing and layout (`Theme.Spacing`)

A 4-point scale.

| Token | Points |
|---|---|
| `hairline` | 2 |
| `xxs` | 4 |
| `xs` | 8 |
| `sm` | 12 |
| `md` | 16 |
| `lg` | 20 |
| `xl` | 24 |
| `xxl` | 32 |

Layout tokens: `screenMargin` 16, `cardPadding` 16, `cardGap` 12 (between cards in a stack), `sectionGap` 24 (between sections), `rowMinHeight` 44 (minimum tap target).

## 5. Corner radii (`Theme.Radius`)

Always `.continuous` corners.

| Token | Points | Use |
|---|---|---|
| `card` | 20 | cards, ring cards, panels |
| `tile` | 14 | tiles inside a card, food plates, quick-add tiles |
| `control` | 12 | primary buttons, inputs, segmented wells |
| `chip` | 8 | small tags |
| `icon` | 7 | settings-style icon squares (30 x 30) |

Shapes: `Theme.Shape.card`, `.tile`, `.control` are ready `RoundedRectangle`s. Capsules are for pills and chips only.

## 6. Components

All in `HealthDesign`, all public.

### Card: `.healthCard(padding:)`
Background `Theme.Surface.card`, radius `card`, padding `cardPadding`, full width, leading aligned. The base of everything below.

### Metric card: `MetricCard`
The Health "highlight" card.
```swift
MetricCard(title: "Protein", symbol: "fish.fill", tint: Theme.Palette.protein,
           value: "142", unit: "g", caption: "of 160 g", trailing: "Today") { optional chart or bar }
```
Row 1: symbol + title in `category` style and the metric color, trailing text (time, "Today") in `.secondary` `footnote`, and a chevron when it opens something (`showsChevron: true`). Row 2: value in `metricLarge` + unit. Row 3: caption in `detail`/`.secondary`. Optional accessory below.

### Ring: `HealthRing`
Activity-style ring: round caps, angular gradient from 80% to 100% of the tint, track at 22% of the tint, second lap over the start past 100% with a soft shadow at the tip. Animates its fill with `Theme.Motion.ringFill` unless Reduce Motion is on.
```swift
HealthRing(progress: 0.72, tint: Theme.Palette.water, lineWidth: 14) { Text("72%").metricValue(Theme.Typography.metricMedium) }
```
Nutrition keeps its own four-ring cluster (`ConcentricRings`), built to the same rules.

### Stat row: `StatRow`
`StatRow(label: "Water", value: "1,250", unit: "ml", tint: Theme.Palette.water)` A row with an optional colored dot, label on the left and value + unit on the right. Use inside a card or a `List`. At accessibility sizes the value moves under the label.

### Section header: `SectionHeader`
`SectionHeader("Today", action: ("Show All", showAll))` `sectionTitle` text with an optional trailing plain button in the accent color. Sits on the page, outside cards, with `xs` below it.

### Pill: `MetricPill`
`MetricPill(value: "42", unit: "g", label: "P", tint: Theme.Palette.protein)` A capsule on `Surface.fill` with a colored dot. For compact macro and drink summaries.

### Buttons: `.healthPrimary`, `.healthSecondary`
- `.buttonStyle(.healthPrimary)`: full width, `headline` white label, accent fill, `control` radius, min height 50, presses to 97%, dims when disabled. One per screen at most (Log, Start Workout, Add Water, Set Alarm).
- `.buttonStyle(.healthSecondary)`: same shape, accent at 15% fill, accent label.
- Toolbar buttons stay system glass: `.tint(.primary)` for neutral ones, the accent only for the one action the screen exists for.

### Empty state: `EmptyStateView`
`EmptyStateView("No drinks yet", symbol: "drop", message: "Tap Add to log your first glass.", actionTitle: "Add Water", action: add)` Wraps `ContentUnavailableView` with the symbol in the accent color and an optional `healthPrimary` button.

### Sheets: `.healthSheet(.short)` / `.healthSheet(.tall)`
`.short` opens at medium and grows to large, `.tall` is full height. Both show the grabber. Sheets use the system background and corners.

### Page: `.healthPage()`
For a `ScrollView` screen: `Theme.Surface.page` behind everything, edge to edge. Lists use `.listStyle(.insetGrouped)` and get the same background on their own.

## 7. Motion and feedback (`Theme.Motion`)

| Token | Value | Use |
|---|---|---|
| `spring` | `.spring(duration: 0.4, bounce: 0.15)` | layout changes, cards appearing |
| `snappy` | `.snappy(duration: 0.25)` | toggles, selection, small moves |
| `ringFill` | `.spring(duration: 1.0, bounce: 0.18)` | ring fills |
| `ringStagger` | 0.09 s | delay between concentric rings, outer first |

Numbers roll (`.contentTransition(.numericText())`, done by `metricValue`). When Reduce Motion is on, rings and cards appear at their final state with no spring.

Sensory feedback (SwiftUI `.sensoryFeedback`), the same events in every app:
- `.success`: something was logged or saved (food, a drink, a set, an alarm).
- `.selection`: tab changes, pickers, segmented controls, swiping between pages.
- `.impact(weight: .light)`: steppers and +/- buttons.
- `.warning`: a limit passed (caffeine late in the day, calories over).
- `.error`: a save failed.
Helper: `.loggedFeedback(trigger:)` is `.sensoryFeedback(.success, trigger:)`.

## 8. Icons

SF Symbols only, `.fill` variants on cards and tab bars, hierarchical rendering for multicolor needs. Shared symbols: calories `flame.fill`, protein `fish.fill`, carbs `leaf.fill`, fat `drop.halffull`, water `drop.fill`, caffeine `cup.and.saucer.fill`, workout `figure.strengthtraining.traditional`, recovery `heart.fill`, sleep `bed.double.fill`, alarm `alarm.fill`, weight `scalemass.fill`. Exposed as `Theme.Symbol.calories` and so on.

## 9. Copy voice

- Short and plain. Say what it is or what it does: "Log", "Add Water", "Start Workout", "Ready to train".
- Sentence case for everything except navigation and tab titles, which are title case like Apple's ("Food Log", "Today").
- Numbers carry units: "1,250 ml", "142 g", "7 h 40 min". Group thousands. No decimals unless they matter (weight, liters).
- Talk to the person, not about the app: "You're 18 g short on protein", not "Protein target not met".
- No exclamation marks, no emoji, no jokes in the UI, no dossier or "classified" language in these apps.
- Empty states say what goes there and how to start, in one line each.
- Errors say what happened and what to do: "Couldn't save. Try again."

## 10. Checklist for a new screen

1. Page is `Theme.Surface.page`, cards are `.healthCard()`.
2. Every number uses a `Theme.Typography.metric*` token through `metricValue`.
3. Data colors come from `Theme.Palette`, the accent only from the environment.
4. Spacing and radii come from `Theme.Spacing` and `Theme.Radius`, no loose numbers.
5. At most one `.healthPrimary` button.
6. Works in light, dark and at the largest accessibility text size.
7. Feedback fires on save; motion respects Reduce Motion.

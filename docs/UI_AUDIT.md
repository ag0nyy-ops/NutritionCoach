# UI audit: where the app deviates from Apple HIG / iOS 27 (before the native pass)

Screenshots of the worst offenders are in `shots/before/` (dark mode, default text size unless noted).

## Worst offenders
1. **Tab structure** (`b_summary`, `b_progress`): five tabs (Summary, Food Log, Strategy, Progress, Search). Progress duplicates what Summary's detail pages already do; names don't match Health/Fitness vocabulary.
2. **Settings behind a letter** (`b_summary`): the profile button is a single initial in a capsule, not an SF Symbol, and it only exists on Summary.
3. **Search tab** (`b_search`): the search field sits under the large title inside the page; it should be the separated glass search tab.
4. **Add Food** (`b_addfood`): custom rounded search field, custom "Adding to Lunch" capsule, five hand-built tiles (Barcode/Label/Photo/Describe/Quick Add) that wrap onto two rows, round "+" buttons on every row, and a hand-built card list in a ScrollView instead of a List.
5. **Food Log** (`b_food`, `b_food_xl`): custom week-day scroller, a summary card that always shows Fiber/Sugar/Sodium even at 0, an in-card "Day complete" toggle, meal sections drawn as separate rounded cards with hand-made headers, and no obvious primary action (just a small "+" in a glass capsule next to an unlabeled copy icon).
6. **Progress** (`b_progress`): a custom six-way range selector, a separate options button, an Insights card, chips and a stack of cards; very dense for one screen.
7. **Summary** (`b_summary`): two cards for today's food (calories and macros) repeat the same numbers; section headers are hand-styled gray titles; cards use a hard-coded dark fill and 26 pt corners.
8. **Plan/Strategy** (`b_strategy`): ScrollView of hand-built rows with Dividers (Program card, math rows) instead of Form/List; the check-in card has five text blocks and three buttons.

## By category
**Icons.** Every icon is an SF Symbol after the last pass, but most are single-colour; hierarchical/palette rendering is used nowhere. The profile button is a letter. Add Food tiles are monochrome-tinted symbols on custom tiles.

**Custom controls that should be native.**
- Capsule menu "Adding to Lunch" (Add Food) → `Picker`/`Menu` in a Form row or toolbar.
- Per-row circular "+" buttons (Add Food) → swipe action plus a tap-to-open detail.
- Week-day scroller (Food Log) → compact `DatePicker` in the toolbar plus previous/next.
- Range selector (W M 3M 6M Y All) → native segmented `Picker` (Health style).
- Chips (weight changes) → `Picker`/`Menu`.
- `NumberRow` text rows and hand-built stat tiles → `LabeledContent`/`Form`.
- Hand-built section headers (`title2` bold gray) → `Section` headers or `.headline`.

**Custom lists that should be `List`/`Form` (insetGrouped).** Add Food results, Food Log meals, Strategy Program card, Expenditure math, Goal setup, Phases detail, Macro settings, Check-in history.

**Custom nav / sheets.** Add Food and Describe are sheets with their own close buttons and no `presentationDetents`; the Goal setup flow is one long scroll (no steps).

**Hard-coded fonts, colours, spacing.** 8× `Color(white:)`, 3× `Color(UIColor…)` (card/page/carbs), 2× `Color(red:)` (phase colours), 9× `.font(.system(size:))` (the big numbers), 23× `RoundedRectangle(cornerRadius:)` with 26 pt, 14× fixed `frame(minHeight:)`. Cards should use `secondarySystemGroupedBackground` / `systemGroupedBackground` and system tints.

**Missing / wrong large titles.** Food Log and Strategy use large titles correctly; Summary's and Food's titles are right but the toolbar glass capsule holds two unrelated actions. Detail pages use inline titles (fine).

**Dense or confusing.** Food Log summary (always shows zeros), Summary's duplicate food cards, Progress's stack, Plan's check-in card, Food Detail's full nutrient panel always expanded, goal setup as one long form.

## Plan
Step 2 tabs (Summary, Food, Plan, Search; Progress moved into Summary details) → Step 3 native components and system colours, haptics → Step 4 usability (primary actions, progressive disclosure, 3-screen first launch) → Step 5 before/after → Step 6 blind review loop.

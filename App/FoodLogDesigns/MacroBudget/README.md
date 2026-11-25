# Food log design 4: macro budget first

Entry view: `FoodLogDesign4MacroBudget` (needs `AppRouter` in the environment and a SwiftData container, like every tab).

Top to bottom:

1. Day switcher (back / forward, tap the title to jump to today).
2. Budget: calories left as the big number, then calorie, protein, carbs and fat bars. A bar is the budget itself and drains as you eat; past the target it turns amber and shows the overage.
3. Fits your budget: foods you've logged before that still fit what's left, ranked by fit, how often you log them and how recently. Protein-dense foods get a boost while there's a real protein gap. Each row shows what it would leave. + logs last time's amount; tap the check to undo.
4. Add something else: meal chips, a search field matched against the food database as you type ("2 eggs" logs 2 eggs), barcode scan, label scan, quick calories, and More ways (the full Add Food sheet).
5. The day's entries, folded into one line until you open them. Removing asks inline on the row.

Stale-day fix: `StaleDayGuard` (in `Logic/`). If the log was idle 30 minutes, or midnight passed since you last touched it, it reloads to today before anything is logged, and says so inline with a way back.

`Logic/` is a small Swift package (`MacroBudgetLogic`) with the budget math, the suggestion ranking and the stale-day rule. It has no SwiftUI or SwiftData, so `swift test` runs it on its own:

```
cd App/FoodLogDesigns/MacroBudget/Logic && swift test
```

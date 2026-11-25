> **License:** source-available, view and learn only. Not open source. See [LICENSE](LICENSE) before cloning, forking or using this code.

# NutritionCoach

## Design

NutritionCoach shares one look with the other health apps (workout, liquid tracker, smart alarm). The tokens and components live in the local package `Packages/HealthDesign`, and the rules behind them are in [Packages/HealthDesign/HEALTH_APPS.md](Packages/HealthDesign/HEALTH_APPS.md). The app sets its accent once at the root with `.healthAccent(.nutrition)`.

## Food tab

`App/Food/FoodLog/` is the food log: what's left of today's budget, "Fits your budget" (foods you log often that still fit, one tap to log), then the day as a time-stamped feed. Tap an entry to change it, swipe left to delete, swipe right to log it again. Nothing asks for confirmation; every add and delete shows an Undo bar for six seconds instead. After 30 idle minutes, or once the day changes, the log jumps back to today before anything is logged.

The budget math, the suggestion ranking and the stale-day rule are in `Packages/MacroBudgetLogic` (`swift test` runs on its own).

## Third-party data

The bundled food database is built by `tools/data/build_foods.py` from data that is not covered by [LICENSE](LICENSE):

- USDA FoodData Central (public domain, CC0 1.0)
- MenuStat, NYC Department of Health and Mental Hygiene, via NYC Open Data

Online lookups (Open Food Facts) are fetched at runtime and never bundled.

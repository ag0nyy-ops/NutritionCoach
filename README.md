> **License:** source-available, view and learn only. Not open source. See [LICENSE](LICENSE) before cloning, forking or using this code.

# NutritionCoach

## Design

NutritionCoach shares one look with the other health apps (workout, liquid tracker, smart alarm). The tokens and components live in the local package `Packages/HealthDesign`, and the rules behind them are in [Packages/HealthDesign/HEALTH_APPS.md](Packages/HealthDesign/HEALTH_APPS.md). The app sets its accent once at the root with `.healthAccent(.nutrition)`.

## Third-party data

The bundled food database is built by `tools/data/build_foods.py` from data that is not covered by [LICENSE](LICENSE):

- USDA FoodData Central (public domain, CC0 1.0)
- MenuStat, NYC Department of Health and Mental Hygiene, via NYC Open Data

Online lookups (Open Food Facts) are fetched at runtime and never bundled.

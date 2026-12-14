# Grocery food database

`build_grocery.py` turns two free public datasets into `grocery.sqlite`, the offline barcode and packaged-food database Nutrition
searches before it ever goes online. It uses the same schema as `App/Resources/foods.sqlite`, so the app opens it read-only and layers
it over the bundled generic foods: `foods.sqlite` (USDA generic + MenuStat restaurants) ← `grocery.sqlite` ← the on-device cache.

## Sources

| Source | What | License |
|---|---|---|
| USDA FoodData Central, Branded Foods | ~450k US packaged foods with GTIN/UPC, label nutrients | Public domain (CC0 1.0) |
| Open Food Facts | Community product database; US products only are kept | ODbL 1.0 (database), DbCL 1.0 (contents) |

Nothing is scraped from commercial trackers (MyFitnessPal, Cronometer, MacroFactor, Nutritionix) and nothing may be.

## How rows are made

- One row per barcode. Barcodes are stored canonical (digits, leading zeros trimmed); UPC-E is expanded to UPC-A on lookup.
- USDA wins when its label passes the checks. Open Food Facts fills what USDA left out (micros, caffeine, serving text) only when the two
  agree on calories and macros (`merge.agree`). A USDA label that fails the checks is replaced by a good Open Food Facts record, and a
  product with no good record is dropped (counted in the report by reason).
- Checks (`nutrients.problems`): negative values, over 902 kcal/100 g, macros over 101 g, sugar over carbs, saturated over total fat,
  sodium/cholesterol/caffeine past what food can hold, and a calorie total that doesn't fit its macros (Atwater).
- Package sizes of the same product (same brand, name and numbers) fold into one search row; the other barcodes become aliases.
- Each row gets a quality score (0–1) that feeds search ranking, and ingredients are kept compressed in `detail` for the ingredient
  explainer (phase 2).

## Build

```sh
python3 tools/fooddb/fetch.py fooddata                       # latest USDA Branded zip + Open Food Facts CSV (~10 GB unpacked)
python3 tools/fooddb/build_grocery.py --usda fooddata/FoodData_Central_branded_food_json_*.zip \
    --off fooddata/en.openfoodfacts.org.products.csv.gz --out App/Resources/grocery.sqlite --report tools/fooddb/report.json
python3 tools/fooddb/coverage.py --off fooddata/en.openfoodfacts.org.products.csv.gz --db App/Resources/grocery.sqlite --sample 1000
```

`grocery.sqlite` and the downloads are gitignored. Tests (no downloads needed):

```sh
cd tools && python3 -m unittest discover -s fooddb/tests -t fooddb
python3 tools/fooddb/make_fixture.py    # refreshes the small Swift test fixture
```

## Shipping and updates

- The app finds `grocery.sqlite` in its bundle or in Application Support, and runs without it (the bundled index plus online lookup).
  If the file is too big to bundle comfortably, ship it as an on-demand download into Application Support instead; the code path is the same.
- Refresh plan: Open Food Facts monthly, USDA Branded when FoodData Central publishes (about twice a year). Each build stamps `meta.bundle`
  with its version, which shows in Settings > Food Data.
- Scans a user saves for a missing barcode (phase 2) live in the writable cache, so a database refresh never overwrites them.

## Open Food Facts obligations (ODbL)

- Attribution: the app lists Open Food Facts, its license and link in Settings > Food Data whenever the grocery database is installed,
  and this repo's README names it under Third-party data.
- Share-alike: `grocery.sqlite` is a derivative database. Anyone who receives it can get it under ODbL, and this folder is the method to
  rebuild it from the public sources (ODbL 4.6b). The rest of the app stays under its own license; ODbL covers the data only.

# Food database, AI logging and custom orders: the plan

Nutrition's pitch is the tracker that shuts up and gets the numbers right, offline. That rests on owning the food data. The work ships in
three phases, each its own branch and pull request that builds and passes tests on its own.

## Phase 1: own database + on-device AI logging (this branch)

- `grocery.sqlite`: USDA Branded Foods + Open Food Facts (US), deduped by barcode, checked, scored, with an FTS index and a barcode index.
  Built by `tools/fooddb` (see its README), layered over the bundled `foods.sqlite`, searched before any network call.
- Barcode lookup works offline: canonical codes, UPC-E expansion, package-size aliases.
- AI logging: Apple's on-device Foundation Models parse "medium mcdonalds fries and 2 eggs" into name, brand, size, quantity and unit,
  and nothing else. Every number comes from the database entry the item is matched to (`DescribeMatching`). Without the model
  (older iPhones, Apple Intelligence off) the rule parser does the same job. A model never supplies calories, so an item with no match
  is left empty for the user to pick, not logged as a guess.
- The "1 serving of fries = 740 kcal" bug: a chain's combo ("Veggie Burger w/ French Fries", loaded fries) could win the search, and a
  menu item's serving is the whole item. Now combos and unnamed chains rank below the plain food, size words pick the database's own
  portion (medium fries = USDA's 145 g order), and one item over 650 kcal is marked "check the portion".
- Marketing line this enables: "AI logging, even without internet", subtext "on supported iPhones".

## Phase 2: missing barcodes and ingredients

### Label + ingredients scan for a barcode that isn't found

- When a scanned barcode has no row, offer "Scan the label". VisionKit's `DataScannerViewController` (or Vision
  `RecognizeTextRequest` on a still photo) reads the Nutrition Facts panel and the ingredients list, all on device.
- A parser turns the panel into serving size, servings per container and per-serving values (calories, fat, saturated and trans fat,
  cholesterol, sodium, carbs, fiber, sugars, added sugars, protein, the four required micros, and caffeine when listed), converts to per
  100 g, and runs the same checks as the build (`nutrients.problems`, Atwater fit). The user confirms or fixes each number before saving.
- Saved in the writable cache (`foodcache.sqlite`) under that barcode as kind "yours", with the ingredients text, so the next scan hits
  it instantly and a database refresh never overwrites it. Nothing is uploaded.
- Tests: OCR fixtures (text captured from real label photos, plus a few deliberately bad ones: blur, curved bottles, dual-column panels,
  Spanish/English) with expected parsed values.

### Ingredient explainer

- Every tracker shows a red bar and says nothing. Nutrition says why, in plain words, with a source, and how strong the evidence is.
- Knowledge base: a local data file (`ingredients.json`), one entry per ingredient or family: names and aliases (e.g. "E129", "Allura
  Red AC", "Red 40"), what it is and why it's used, the concern if there is one, the evidence strength (strong / some / weak / none
  found), who says so (FDA, EFSA, WHO/IARC, Dietary Guidelines for Americans) with a link, and the date it was last checked.
- Rules: flag only what a cited body flags (e.g. added sugars and sodium against the Dietary Guidelines, trans fat, IARC
  classifications, EFSA opinions on specific additives, allergens the user marks). Never rank a food as bad because an ingredient sounds
  chemical. "Ascorbic acid" is vitamin C and says so.
- UI: on a food's page, an Ingredients section lists flagged items first, each tappable for the plain-words explanation and source;
  everything else is listed plainly. No scores, no scary colours for weak evidence.
- Tests: alias matching against real ingredient lists from the `detail` table, and a check that every entry has a source.

## Phase 3: components and custom restaurant orders

### Component breakdown

- A logged dish can hold components (patty, bun, cheese, ketchup...), each with an amount in a real unit: tsp, tbsp, cup, oz, g, slice,
  piece, whichever is the closest natural unit for that component (never none/light/regular/extra).
- The dish view shows which component carries the most calories and each macro, lets the user switch components off, resize them, or
  add extras, and the totals update live.
- Storage: `LogEntry`/`LogRecord` gain an optional `components` list (food key, grams, unit, amount), so a modded order is saved as eaten
  and syncs to the Mac like any entry. A dish without components logs exactly as today.
- "Save as my usual" stores the modded dish so it is one tap next time.
- The on-device model may propose the components of a dish it recognises; their numbers always come from data.

### Restaurant CUSTOM entries

- Searching a chain ("subway", "chipotle") shows "<Chain>, CUSTOM" at the top, then the known menu.
- Searching a specific item ("mcdonald's quarter pounder cheese") shows two rows: the regular item and "<item>: CUSTOM".
- CUSTOM opens a sheet. The main action is "Scan receipt"; "Input manually" sits at the bottom. Manual opens the builder pre-filled with
  the item's default build.

### Receipt and wrapper-sticker scanning

- VisionKit/Vision OCR on the receipt or the sticker on the wrapper, on device. Detect the chain from the header, then map each line and
  its modifiers ("NO PICKLE", "XTRA ONION", "ADD BACON", "LT ICE") to that chain's components and amounts.
- An unknown restaurant still works: the dish is split into components in the closest natural units for the user to confirm.
- Tests: OCR fixtures of real receipts and stickers per chain (McDonald's, Burger King, Arby's, Chipotle first), with expected
  components and amounts.

### Chain data

- Data-only files, one per chain (`chains/<chain>.json`): item types, default builds, components with the chain's own published
  per-component nutrition where it publishes it, modifier words, and a source note (URL, date checked). No code per chain.
- Priority list: the 55 chains in the weekly menu watch list, in its order. Chipotle comes first because it is the most customised
  order, then McDonald's, Subway, Taco Bell, Chick-fil-A, Wendy's and Burger King.
- Refresh: the weekly menu watch flags changed menus; a changed chain file is reviewed before it ships.

### The builder (visual, not a list)

- Not a delivery-app checklist. An illustrated container sits at the bottom of the screen (a bowl, burrito, sub roll or bun, per chain
  and item type) and visibly fills in as components are added.
- Large markers above it name what to add, from the chain's data: for Chipotle "Add meat", "Add rice", "Add beans", "Add other". Each
  marker opens a compact picker with real-unit amounts. The illustration and the running total update live. Tapping a layer adjusts or
  removes it.
- Drawn with SwiftUI Canvas and layered shapes (or vector assets) in the HealthDesign style, so it looks like the rest of the app family.
  Respects Reduce Motion (layers appear without animation) and VoiceOver (each layer is labelled with its name and amount, and the total
  is read when it changes).
- Original design. Not a copy of any other tracker's UI.

## Not doing

- Scraping commercial trackers' databases.
- Letting any model put a number in the log.
- Publishing the grocery database anywhere public without a decision on it first.

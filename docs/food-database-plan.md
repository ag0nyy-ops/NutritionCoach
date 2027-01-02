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

### "Fit it" suggestions

When a custom build would push the day over budget, the builder suggests the smallest low-regret change that brings it back in: remove
an item, go light on it, or downsize a double. It shows as one tap with the result, like "drop the queso: −120 kcal, fits".

- **Score each item by what it saves against what it costs, not by macro category.** Every removable item or amount is a candidate.
- **Protein has a target and a soft ceiling** (default about 120% of the target, tunable in Settings: a 150 g goal is fine up to about
  180 g). Under the ceiling, protein is the last thing cut. Past it, the extra protein counts as wasted (230 g on a 150 g goal) and the
  item supplying it becomes a top candidate, so a double meat that overshoots gets "drop the extra chicken" first.
- **A fatty protein item can still be the right cut.** When the build is over on fat or calories and the main contributor is something
  like a burger patty with about as much fat as protein, dropping it can be the cleanest fix even though it loses a lot of protein, as long
  as the day stays near the protein target. The trade is shown plainly, like "drop one patty: fat and protein both go down, fits".
- The same rules drive the generator's portion solver.
- The builder mockups will show the suggestion under the total.

### Split pieces and leftovers

Items that come cut show as pieces: a Subway footlong as 2 halves, a Jersey Mike's giant as 4, pizza as its slices. Under each piece's
glyph the builder shows that piece's calories (a 1,180 kcal footlong shows 590 kcal under each half), with macros a tap away. The user
logs any number of pieces now; the rest go to a leftovers list to log later in one tap ("I'll eat one half now and the other tomorrow").
The piece count comes from the chain's own cut, and the day-budget generator can offer a saved leftover as an option.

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

## Next build: weigh-ins, generated meals and nudges

These come after the database work above. Weigh-in mode goes first.

### 1. Weigh-in mode (first)

For a sport with weigh-ins (wrestling first): the user sets a weigh-in date and a target weight, and the app plans the days back from it.

- **Weight in:** reads body mass from HealthKit (`HKQuantityType(.bodyMass)`), the same trend weight the coach already uses. A manual
  entry in the app still works when there's no scale data.
- **The plan:** the needed loss is spread over the days left, then held inside the app's existing plan limits from `Strategy`:
  at most 1.5% of body weight per week, and never under the coach floor, max(1,200, 0.75 × BMR). The daily target comes from the same
  `TargetWriter` path as every other target, so nothing new can go under the floor.
- **When it can't be done safely:** the app says so plainly ("you can't reach 145 by Jan 10 inside safe limits") and shows the closest
  safe weight by that date, with the plan for that weight. It never stretches the limits to make the date.
- **What it never does:** no dehydration, sauna, spitting, water-cut or "make weight the last day" advice, no diuretics or laxatives,
  and no target under the floor. If the user asks for any of that, the app doesn't give it.
- **Screens (SwiftUI, HealthDesign style):** a Weigh-in card on Today with days left, today's target and where the trend is against
  the plan line; a setup sheet (date picker, target weight, current weight from Health); and a chart of the trend against the plan,
  with the closest safe weight marked when the target is out of reach.
- **Re-planning:** the plan is redone each morning from the latest trend weight, so a good or bad week moves the daily target, never
  the limits. After the weigh-in date the mode ends and asks what's next (hold weight, next weigh-in, or back to the normal goal).
- **Tests:** a reachable target lands on the date; an unreachable one is capped at 1.5%/week and reports the closest safe weight; no day
  goes under the floor for any start weight, date or BMR.

### 2. "Generate a ___" under every Add button

"Generate a breakfast / lunch / dinner / snack" fills a meal that fits what's left of the day.

- **A day budget, not one meal at a time.** Before an earlier meal is generated, each later meal's share is held back: breakfast leaves
  room for lunch and dinner, lunch leaves room for dinner. The split comes from the user's own logged history (their usual share per
  meal); with no history it uses a default split.
- **No meal dumps.** Any single meal is capped (default about 40% of the day's calories, tunable), so dinner never has to take a
  leftover 1,000 kcal. If the day is already off, the remaining meals share the difference instead of one meal taking it all.
- **Later meals re-plan** from what was actually eaten, not from the old plan.
- **Real numbers:** the on-device model only picks foods; a solver adjusts the portions until calories and macros fit, using database
  numbers. The model never puts a number in the log. Everything stays inside the plan limits and the floor.
- **The user's own food:** picks come from what they actually log and buy first, so the result looks like their week.
- **Eating out:** "generate from Chipotle" builds the order in that chain's CUSTOM builder (see below).
- **One tap to log it**, or swap one item and let the solver re-fit the rest.
- **A few options side by side,** one per effort level, all fitting the same day budget:
  - **A lot of steps:** a real cooked recipe.
  - **A few steps:** simple assembly or a quick cook.
  - **Instant:** no cooking, grab-and-go items and packaged foods the user actually buys.
  - **Fast food:** a chain order or CUSTOM build that fits.
  The user picks one, then logs it or swaps an item.
- **Calories and protein are the firm targets; carbs and fat trade against each other by calories** (1 g carb is about 4 kcal,
  1 g fat about 9 kcal), within sane bounds: a fat floor always stays, and carbs never go to zero on training days. So when little
  of the carb budget is used, the solver can spend it on a fattier, higher-protein pick (at McDonald's, the higher-protein item
  even if it's fattier). Whenever an option trades, it says so in one plain line, like "uses your leftover carbs as fat, same calories".

### 3. "Generate for me" inside every chain CUSTOM builder

The same generator, limited to that chain's menu items and modifiers. It fills the builder (the bowl, the sub, the burger) with a build
that fits the day budget above, which the user can then change layer by layer before logging.

### 4. Saved orders ("my usual")

Any custom build or logged meal can be saved as a usual, with its mods and amounts. Usuals show at the top of that chain's search and in
"Add", and log in one tap. Changing a usual's mods updates it or saves a new one, the user's choice.

### 5. "At a chain" nudge (opt-in, off by default)

- Off until the user turns it on in Settings, which shows a clear explainer first: what it does, that it only works near chains on the
  list, and that nothing about where they are leaves the phone.
- Location permission is asked only after they opt in. It uses Core Location region monitoring (`CLMonitor` on iOS 17 and later) for
  nearby chain locations only, kept under the system's region limit by watching the closest ones. All on-device; no location is stored
  or uploaded.
- On arrival a local notification opens that chain's CUSTOM builder, or logs their saved usual there in one tap.
- With location off it falls back to a time-based "log lunch?" nudge with saved orders on top.
- Turning it off stops all monitoring at once.

### 6. Cleaner swaps

When a scan or search flags ingredients (the ingredient explainer in phase 2), the app suggests a similar product without the flagged
ingredients from the same category, with the reason in plain words and the source of the concern. It only suggests; it never swaps a
log entry on its own.

### 7. New menu item alerts

The weekly menu watch (chain data above) notes new items at the chains a user eats at. New items show in that chain's search with a
"new" mark, and, if the user wants it, a quiet note in the weekly check-in. No push notification by default.

## Not doing

- Scraping commercial trackers' databases.
- Letting any model put a number in the log.
- Publishing the grocery database anywhere public without a decision on it first.

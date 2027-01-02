# Ingredient explainer data

`Packages/NutritionCore/Sources/NutritionCore/Resources/ingredients.json` is the reference list behind the ingredient explainer: when a scanned
ingredients list contains something worth knowing about, the app shows *why* in plain English
instead of a red bar with no reason.

It covers about 285 ingredients that show up often on US labels: colors, sweeteners, sugars by every
label name, fats, sodium sources, preservatives, emulsifiers and thickeners, phosphates, flour
treatments, added vitamins, caffeine sources (including guarana) and the label names of the 9 major
US allergens plus other gluten grains.

## Ground rules for the text

- Every entry says plainly when something is considered safe. Most of the list is `fine`.
- No scare words and no ranking by fear. The test rejects words like "toxic", "poison" and "chemical".
- `why` is at most two sentences and about 300 characters, written for someone in a grocery aisle.
- Every claim in `why` comes from at least one listed source (FDA, EFSA, WHO/IARC, NIH, CDC,
  the American Heart Association or a peer-reviewed study).
- When agencies disagree (aspartame, titanium dioxide, carrageenan), the text says who says what.

## File layout

```json
{
  "version": 1,
  "updated": "2026-12-14",
  "notes": "...",
  "sources":    { "fda-red3": { "org": "...", "title": "...", "url": "https://..." } },
  "categories": [ { "id": "color_synthetic", "name": "Synthetic colors", "description": "..." } ],
  "ingredients": [ { ...entry... } ]
}
```

### Entry fields

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Stable kebab-case key, e.g. `red-40`. Never reuse or rename; saved data may point at it. |
| `name` | yes | Display name, e.g. "Red 40 (Allura Red AC)". |
| `category` | yes | One of the `categories[].id` values. |
| `flag` | yes | How much attention it deserves for a typical person (see below). |
| `evidence` | yes | How solid the evidence is behind what `why` says (see below). |
| `concern` | yes | How strong the evidence is that it's a health worry at normal amounts: `strong`, `mixed`, `weak` or `none`. Separate from `evidence`, which also covers being sure something is fine. The food score uses this. |
| `byAmount` | no | `true` for salt and added sugars: they cost score points by how much there is, never a hard cap. |
| `why` | yes | One or two plain sentences: what it is and why it's flagged, or that it's generally fine. |
| `aliases` | yes | Lowercase, already-normalized strings to match on a label, including E-numbers (`e129`). |
| `eNumber` | no | The EU code, e.g. `E129`. Its lowercase form is always one of the aliases. |
| `mattersFor` | yes | Groups who should pay closer attention, from the fixed list below. Can be empty. |
| `sources` | yes | One or more keys into `sources`. |
| `status` | no | A short regulatory note, e.g. a revocation date or a ban elsewhere. Required when `flag` is `avoid`. |

### `flag`

| Value | Use it for | Suggested UI |
|---|---|---|
| `fine` | Considered safe for most people at normal amounts. | Neutral; show only if the person has a matching `mattersFor`. |
| `watch` | Fine for most people, but there's an open question or it matters for some groups. | Soft highlight with the reason. |
| `limit` | Something most people eat too much of (added sugar, sodium, saturated fat, processed meat curing salts). | Highlight; tie it to the daily totals the app already tracks. |
| `avoid` | No longer allowed in US food (partially hydrogenated oil, BVO, Orange B). Seeing it usually means an old or imported product. | Strong highlight with the `status` line. |

### `evidence`

| Value | Meaning |
|---|---|
| `strong` | Consistent human evidence or long-settled regulatory agreement. |
| `moderate` | Good evidence and regulators agree, but human data is thinner. |
| `limited` | Few studies, mostly animal or short-term. |
| `disputed` | Credible bodies or studies disagree. |

### `mattersFor` values

`kids`, `pregnancy`, `pku`, `diabetes`, `heart_disease`, `high_blood_pressure`, `kidney_disease`,
`ibs`, `celiac`, `lactose_intolerance`, `sulfite_sensitive`, `asthma`, `caffeine_sensitive`,
`vegan`, `vegetarian`, `allergy_milk`, `allergy_egg`, `allergy_peanut`, `allergy_tree_nut`,
`allergy_soy`, `allergy_wheat`, `allergy_fish`, `allergy_shellfish`, `allergy_sesame`.

These line up with things a person can set in their profile, so the app can turn a `fine` entry
into a personal warning (for example, aspartame for someone with PKU, or guarana for someone who is
pregnant).

## Matching a scanned label

Normalize OCR text the same way the aliases are stored (`normalize()` in the test shows the exact
rules):

1. Lowercase, and turn curly apostrophes into `'`.
2. Replace anything other than letters, digits and `& # ' . - /` with a space.
3. Join E-numbers written with a space or hyphen: `E 102` and `E-102` become `e102`.
4. Collapse repeated spaces.

Then match aliases as whole words, **longest alias first**, so "soy lecithin" wins over "soy",
"cream of tartar" wins over "cream" and "barley malt syrup" wins over "barley". Every alias belongs
to exactly one entry, so a match is never ambiguous.

Label parentheses matter: in `leavening (baking soda, sodium acid pyrophosphate)` both inner items
should be matched on their own, so scan the whole string rather than splitting only on commas.

## Editing

1. Change `ingredients.json` directly (keep the 2-space indent).
2. Add any new source to `sources` with an `https` link to the agency or journal page.
3. Run the check from the repo root:

   ```
   python3 -m unittest tools/data/test_ingredients.py
   ```

The test checks required fields, allowed values, unique ids and aliases, normalized aliases, that
every E-number is matchable, the length and tone of `why`, that every source exists and is used, and
that the file has at least 200 entries.

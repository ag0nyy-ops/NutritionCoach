# Guided diet setup: design notes

## What it is
A short, skippable questionnaire (5 one-screen questions, plain language) that turns your answers into a protein / carbs / fat split for your calorie target, then ends on a summary screen with editable numbers. It never changes your calorie target, only how those calories are split.

## When it shows (updated trigger)
- **Not in onboarding.** It is shown **once, as a sheet, the first time you open the Plan tab with no program chosen** (or when you start choosing your first program).
- Skippable at any point. Whether you skip, close or finish, a flag is stored (`dietSetupState` = `shown` or `completed` in the shared defaults) and it **never auto-shows again**.
- Until then the app runs on the **balanced default split** from the calorie target (what it uses today: protein 2.2 g/kg capped at 40% of calories, fat at its floor of 0.8 g/kg, carbs the rest), so Summary, rings and logging work from first launch.
- A **"Redo Diet Setup" row in the Plan tab** reopens it any time.
- No popups, no repeat prompts, no badges.
- The Summary rings already order themselves by the resulting target split (largest share of target calories outermost), so nothing extra is needed there.

## The five questions and what each does
All rules are deterministic and unit-tested; the same answers always give the same split. Protein is set in g per kg of body weight, fat as a share of calories, carbs are what is left.

| # | Question | Answers | Effect |
|---|---|---|---|
| 1 | What is your goal? (pre-filled from your Goal) | lose / maintain / gain | Protein base: lose +0.4, gain +0.2, maintain 0 (on top of 1.6 g/kg) |
| 2 | How do you train? | none / light / strength training / endurance | Strength +0.2 g/kg protein; endurance: fat share -3 points |
| 3 | Would you rather eat more carbs or more fat? | more carbs / no preference / more fat | Fat share of calories: 22% / 27% / 40% (before the adjustments below) |
| 4 | When do you feel fullest? | after protein and fat / after carbs / not sure | Protein-and-fat: +0.2 g/kg protein and fat share +3 points; carbs: fat share -3 points |
| 5 | Which staples do you eat most? (pick any) | carb staples (rice, pasta, bread, potatoes), protein staples, fat staples (nuts, oils, cheese, avocado) | 2 or more carb staples: fat share -2 points; 2 or more fat staples: +2 points. Protein staples change nothing (protein is set by weight) |

Order of rules: protein target, then fat share, then **floors and caps**, then carbs = remainder.

## Floors and caps (always applied, whatever the answers)
- **Protein floor: 1.6 g/kg body weight** (it beats the 40% share cap when the two conflict at low calories: found while building, the original low-calorie example had the cap winning at 1.44 g/kg) (the point above which extra protein stopped adding lean mass in a pooled analysis of 49 trials). **Protein cap: 2.6 g/kg and 40% of calories** (the cap already in the app).
- **Fat floor: the larger of 0.6 g/kg and 20% of calories.** 20% is the lower end of the national dietary range for fat; 0.6 g/kg keeps a floor for heavier bodies at low calories.
- **Fat share ceiling 45%**, **fat share minimum 20%** (so "more carbs" never goes below the floor above).
- **Carbs:** never negative. Under 50 g/day shows a plain note on the summary screen, no block.
- If the calories are too low to fit both floors, protein is kept, then the fat floor, and carbs drop to what is left; the summary screen says so. The calorie target itself and the existing coach floor (max of 1,200 and BMR) are untouched.

## Worked examples (80 kg unless noted; protein / carbs / fat in grams)
| Case | Calories | Answers | Protein | Carbs | Fat |
|---|---|---|---|---|---|
| Cutting | 2,000 | lose, strength, no preference, fuller on protein/fat | 192 | 158 | 67 |
| Maintenance (75 kg) | 2,500 | maintain, light, no preference, not sure | 120 | 336 | 75 |
| Bulking | 3,200 | gain, strength, more carbs, fuller on carbs | 160 | 480 | 71 |
| High-fat preference, cutting | 2,000 | lose, light, more fat, fuller on fat | 176 | 109 | 96 |
| Low calories (90 kg) | 1,300 | lose, strength, no preference, fuller on protein/fat | 144 | 60 | 54 |

## Tests that would ship with it
Each question's effect in isolation; every floor and cap binding (protein floor and cap, fat g/kg floor, 20% floor, 45% ceiling); the low-calorie squeeze order; skipping gives exactly the balanced default; the five worked examples above; unit independence (the same split for lb and kg users); and the "never auto-shows again" flag (shown once, then not again after skip, close or finish).

## Sources (checked this session)
- Protein floor: Morton RW et al., *Br J Sports Med* 2018;52:376-384, systematic review of 49 studies, benefit of extra protein plateaus around 1.6 g/kg/day for fat-free mass gains. https://pubmed.ncbi.nlm.nih.gov/28698222/
- Higher protein while cutting, and a fat range of 15-30% of calories for lean, training people: Helms ER, Aragon AA, Fitschen PJ, *J Int Soc Sports Nutr* 2014;11:20. https://pmc.ncbi.nlm.nih.gov/articles/PMC4033492 (the paper allows down to 15% fat in contest preparation; this proposal deliberately stays at 20%).
- A wide range of macronutrient splits (low fat to low carb) works similarly for body composition, so preferences can drive the split: Aragon AA et al., ISSN position stand on diets and body composition, *J Int Soc Sports Nutr* 2017;14:16. https://jissn.biomedcentral.com/articles/10.1186/s12970-017-0174-y
- Fat 20-35% and protein 10-35% of calories (adult ranges): US National Academies, Dietary Reference Intakes macronutrient report (AMDR); a 2024 letter report is reviewing the ranges. https://www.ncbi.nlm.nih.gov/books/NBK610328/ (the 45-65% carbohydrate range is also part of the AMDR but I did not confirm it in a source this session; it is not used here).

## What is a design choice, not a sourced number
The specific adjustments in the table (+0.4, +0.2, 22/27/40%, 3 and 2 points) are my choices to turn preferences into a split inside the sourced limits; the sources give the floors and the ranges, not these steps. Tell me if you want any of them changed.

## What I need from you
Approve, or edit, the questions, the adjustment values and the floors above. Then I'll build it as its own commit with the tests.

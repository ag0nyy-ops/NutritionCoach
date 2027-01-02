"""Red Lobster US: raw/redlobster.txt -> csv/redlobster.csv. raw is the official Nutritional Information PDF
(linked from the redlobster.com footer; valid from 11/16/26) read row by row from its text layer:
'SECTION[ > subsection]|name|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Dish values include fixed sides and condiments but not side choices, which are their own rows (components)."""
import csv, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
def title(s):
    return ' '.join(w.capitalize() if w.isupper() and len(w) > 1 else w for w in s.split())
SAUCES = {'Cajun Butter Sauce', 'OLD BAY® & Butter Sauce', 'RL Signature Butter Sauce', 'Roasted Garlic Butter Sauce', 'Simply Steamed'}
# subsection -> (suffix for choice/sauce rows, used_in text)
CHOICE = {
    'Create Your Own Ultimate Feast®': ('Ultimate Feast choice', 'Create Your Own Ultimate Feast: pick your entrée choices'),
    'Shrimp Your Way': ('Shrimp Your Way choice', 'Shrimp Your Way: pick your shrimp preparations'),
    'Monday Endless Shrimp®': ('Endless Shrimp choice', 'Monday Endless Shrimp: pick a shrimp preparation each round'),
    'Create Your Own Family Feast': ('Family Feast choice', 'Create Your Own Family Feast: pick your entrée choices'),
}
SAUCE_CTX = {
    'Crab Your Way': ('Crab Your Way, 1 lb', 'sauce for Crab Your Way (1 lb crab)'),
    'Seafood Boils': ('Seafood Boil', 'sauce for a Seafood Boil'),
    'Crab Your Way Family Meal': ('Crab Your Way Family Meal, 3 lb', 'sauce for the Crab Your Way Family Meal (3 lb crab)'),
    'Seafood Boils Family Meal': ('Family Seafood Boil', 'sauce for a Family Seafood Boil'),
}
SUFFIX = {'LUNCH SPECIALS': 'lunch', 'FAMILY SIDES': 'family size', 'KIDS MENU': 'kids'}
def main(src, out):
    rows, seen = [], set()
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = line.split('|'); assert len(c) == 13, line
        full, name, v = c[0], c[1], c[2:]
        top, _, sub = full.partition(' > ')
        sec = title(top)
        kind, used, serving, note = 'item', '', '1 order', ''
        if sub in CHOICE:
            kind, used = 'component', CHOICE[sub][1]; name = f'{name} ({CHOICE[sub][0]})'
        elif sub in SAUCE_CTX and (name in SAUCES or name.startswith('Add Cajun Sausage')):
            kind, used = 'component', SAUCE_CTX[sub][1]
            if name in SAUCES: name = f'{name} ({SAUCE_CTX[sub][0]})'
            else: used = 'add-on for a Seafood Boil'
        elif top == 'ADD TO ANY ENTRÉE':
            kind, used = 'component', 'add to any entrée'; name += ' (add-on)'
        elif top == 'SIDES':
            kind, used, serving = 'component', 'side choice for an entrée', '1 side'
            if name == 'Add Bacon': used = 'add-on for a side (baked potato, mac & cheese)'
        elif top == 'DRESSINGS & CONDIMENTS':
            kind, used, serving = 'component', 'dressing or condiment', '1 serving'
        elif top in ('ALCOHOLIC DRINKS', 'WINE', 'BEER', 'NON-ALCOHOLIC DRINKS'):
            serving = '1 drink'
        if sub and kind == 'item': sec = f'{sec}: {sub}'
        if kind == 'item' and top in SUFFIX: name = f'{name} ({SUFFIX[top]})'
        key = (name, tuple(v))
        if key in seen: continue
        seen.add(key)
        rows.append(dict(section=sec, name=name, serving=serving, kind=kind, used_in=used, note=note, **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])

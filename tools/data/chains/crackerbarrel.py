"""Cracker Barrel US: raw/crackerbarrel.txt -> csv/crackerbarrel.csv. raw is the dish list behind Cracker Barrel's
'Nutrition & Allergen Guide' (crackerbarrel.com/nutrition links app.everybite.com/widget/c8c10a83), one row per dish:
'category|name|serving grams|serving size|size|cal|cal from fat|fat|sat|trans|chol|sodium|carbs|fiber|sugars|protein'.
Rows that are all zero are pick-your-own plates (Country Vegetable Plate, Classics Sampler, Pick 2) and are dropped.
A dish repeated in a second category with the same numbers is kept once."""
import csv, re, sys
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
COMP = {'Sauces', 'Salad Dressing', 'Add-Ons', 'Syrups', 'Breads', 'Misc.'}
def size_of(name):
    for pat, f in ((r'^(.*?) \((\d+(?:\.\d+)?) oz\.\)$', lambda m: f'{m.group(2)} oz'),
                   (r'^(.*?) \((\d+) fl\. oz\.\)$', lambda m: f'{m.group(2)} fl oz'),
                   (r'^(.*?) \((1 each|1 slice|1 scoop|187 mL|half portion)\)$', lambda m: m.group(2)),
                   (r'^(.*?) \((half gallon|Half Gallon)\)$', lambda m: 'half gallon'),
                   (r'^(.*?) (Cup|Bowl)$', lambda m: m.group(2)),
                   (r'^(.*?) (Pitcher)$', lambda m: 'pitcher'),
                   (r'^(.*?) \((Hot|Iced)\)$', lambda m: m.group(2)), (r'^(.*?) (Hot|Iced)$', lambda m: m.group(2)),
                   (r'^(.*?) \((each)\)$', lambda m: '1 each')):
        m = re.match(pat, name)
        if m: return m.group(1).strip(), f(m)
    return name, None
def main(src, out):
    rows, seen = [], set()
    for l in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = l.split('|'); assert len(c) == 16, l
        cat, name, g, v = c[0], c[1].replace('{f1}', 'ñ'), c[2], c[5:]
        if all(x in ('0', '') for x in v): continue
        if (name, tuple(v)) in seen and not cat.startswith('Catering') and not cat.startswith('Family Meal'): continue
        seen.add((name, tuple(v)))
        base, size = size_of(name)
        kind = 'component' if cat in COMP else 'item'
        used = {'Sauces': 'sauce', 'Salad Dressing': 'salad dressing', 'Add-Ons': 'add-on', 'Syrups': 'pancake syrup',
                'Breads': 'bread that comes with the meal', 'Misc.': 'extra'}.get(cat, '')
        if cat == 'Drinks' and base.startswith("Kid's "): size = size or 'kids'
        sec = cat.replace('Catering ', 'Catering: ') if cat.startswith('Catering') else cat
        if cat == 'Misc.': sec = 'Extras'
        gg = int(g) if g and int(g) >= 20 else ''
        rows.append(dict(section=sec, name=base, serving=size or (f'{g} g' if gg else '1 serving'), serving_g=gg, kind=kind,
                         used_in=used, note='', **dict(zip(NUT, v))))
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])

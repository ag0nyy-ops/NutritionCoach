"""Slim Chickens US: raw/slimchickens.txt -> csv/slimchickens.csv. raw is the chain's own 'Nutritional & Allergen Info'
page (https://www.slimchickens.com/nutritional-and-allergen-info, linked as 'Nutrition & Allergies' from every page of
slimchickens.com), copied row by row from its HTML: 'name|serving|serving_g|cal|fat_cals|fat|sat|trans|chol|sodium|carbs|fiber|sugar|protein'.
Lines starting with '#' are the page's section headings. 'Boneless Haul' and the Kids 4 Piece Tender Bites Meal show only a
calorie range on the page (no row), so they add nothing. Tenders, wings and bites are printed per piece."""
import csv, re, sys
PDF = ['serving', 'serving_g', 'cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SIDE_SIZES = ('Regular', 'Large')
def main(src, out):
    rows, seen, sec = [], set(), ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('#'):
            h = line[1:]
            if h in ('Search Nutrition & Allergens', 'Boneless Haul', "Kid's 4 Piece Tender Bites Meal", 'Kids Meals') or 'calories' in h: continue
            sec = h; continue
        c = line.split('|'); assert len(c) == 14, line
        name = c[0].strip(); v = dict(zip(PDF, [x.strip() for x in c[1:]]))
        serving = v['serving']; note = []; kind, used = 'item', ''
        size = ''
        m = re.match(r'(.*) – (\d+)oz$', name)
        if m: name = m.group(1)
        m = re.match(r'(.*) – 1 gallon$', name)
        if m: name = m.group(1)
        m = re.match(r'(.*) \(side substitution\)$', name)
        if m: name = m.group(1); note.append('side substitution')
        m = re.match(r'(Small|Large) Crowd (.*)$', name)
        if m: name, size = m.group(2), m.group(1).lower() + ' crowd'; note.append('catering size')
        m = re.match(r'(.*) (Regular|Large)( – No Dressing)?$', name)
        if m:
            name, size = m.group(1), m.group(2).lower()
            if m.group(3): name += ', no dressing'
        m = re.match(r'(Waffle) \((5\.4oz cooked)\)$', name)
        if m: name = m.group(1); serving = serving + ' (5.4 oz cooked)'
        serving = re.sub(r'^1 Each$', '1 each', serving)
        if size: serving = f'{size} ({serving})'
        if sec in ('Tenders & Wings', 'Tender Bites'):
            kind, used = 'component', 'tender, wing and bite meals and hauls (per piece)'
        elif sec == 'Chicken & Waffles':
            kind, used = 'component', 'chicken & waffles'
        elif sec == 'Sides':
            if name == 'Garden Salad Tray': note.append('catering')
            elif 'crowd' not in size: kind, used = 'component', 'meal side'
        elif sec == 'Sauces & Dressings':
            kind, used = 'component', 'dipping sauce or dressing'
        if name == 'Garden Salad Tray': kind, used = 'item', ''; note.append('catering')
        if sec.startswith('Tender Mac'): note.append('without toast or drink')
        r = dict(section=sec.replace(' (without toast or drink)', ''), name=name, serving=serving, serving_g=v['serving_g'], kind=kind, used_in=used,
                 note='; '.join(dict.fromkeys(note)), **{k: v[k] for k in NUT})
        key = tuple(r.values())
        if key in seen: continue
        seen.add(key); rows.append(r)
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])

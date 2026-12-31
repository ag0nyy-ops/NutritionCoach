"""Golden Chick US: raw/goldenchick.txt -> csv/goldenchick.csv. raw is the three nutrition tables (Proteins, Salads, Sides)
on the chain's own page https://goldenchick.com/nutrition/ (TablePress tables tablepress-1/2/3, page modified 2022-10-13,
linked from the goldenchick.com menu), copied row by row: 'name|serving|grams or ounces|cal|fat|sat|trans|chol|sodium|carbs|fiber|sugar|protein'.
'#T' lines start a table; a line with an empty first cell is its header; a row with only a name ('Salads', 'Dressing',
'Extras') is a sub-heading. The page also hides an older mobile copy of the tables (tablepress-5/6/7, with items no longer
on the desktop page); it was not used."""
import csv, re, sys
VAL = ['cal', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SIDES = {'Fresh Salad', 'Green Beans', 'Mac & Cheese', 'Mashed Potatoes', 'Cole Slaw', 'Fried Okra', 'Dirty Rice', 'Battered Fries', 'Corn Nuggets'}
def main(src, out):
    rows, seen, sec, sub = [], set(), '', ''
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        if line.startswith('#T'): sec, sub = line.split()[-1], ''; continue
        c = line.split('|'); assert len(c) == 13, line
        if c[0] == '': continue
        if all(x == '' for x in c[1:]): sub = c[0]; continue
        name, cnt, size, v = c[0], c[1], c[2], c[3:]
        note, kind, used, serving, grams = [], 'item', '', cnt, ''
        if sec == 'Proteins':
            grams = size
            serving = '1 piece' if cnt == '1pc' else cnt.replace('100g', '100 g')
            if name.endswith('*'): name = name[:-1]
            m = re.match(r'(Tenders|Legs|Wings|Thighs|Breast) - (Grilled|Fried|Roasted)$', name)
            if m:
                part = {'Tenders': 'Tender', 'Legs': 'Leg', 'Wings': 'Wing', 'Thighs': 'Thigh', 'Breast': 'Breast'}[m.group(1)]
                name = f'{m.group(2)} {part}'
            if name.endswith('Wings'): name = name[:-1]
            if name == 'Wings': name = 'Wing'
            if name == 'Chicken Salad': kind, used = 'component', 'chicken salad sandwich or plate (per 100 g)'
            else: kind, used = 'component', 'chicken, tender, wing and catfish meals (per piece)'
            if name == 'BBQ Wing': note.append('sodium 7932 mg and carbs 7 g are as printed (looks like a typo on the page)')
        elif sec == 'Salads':
            grams = size
            if sub == 'Salads': name = f'{name} Salad'.replace('Salad Salad', 'Salad'); serving = '1 salad'
            else: kind, used = 'component', 'salad dressing or topping'; serving = '1 packet' if cnt == '1pk' else cnt
            if name == 'Side Salad': kind, used = 'component', 'meal side'
        elif sec == 'Sides':
            serving = f'{size} oz' if size not in ('N/A', '') else '1'
            if sub == 'Extras':
                if name == 'Chicken Salad': continue  # copy of the Fried Catfish row on the page; the real values are in Proteins
                if name in SIDES: continue  # Corn Nuggets repeated with the same values
                if name in ('Country Gravy', 'Lotta Zing Sauce', 'Lotta Zing Spice', 'BBQ Sauce', 'Honey Mustard', 'Buttermilk Ranch', 'Jalapenos'):
                    kind, used = 'component', 'sauce, gravy or topping'
                elif name == 'Yeast Roll': kind, used = 'component', 'meal bread'
            else:
                kind, used = 'component', 'meal side'
            if serving == '1': serving = '1 serving'
        nut = dict(zip(VAL, v)); nut['cal_from_fat'] = ''
        r = dict(section=sec if sub in ('', sec) else f'{sec} - {sub}', name=name, serving=serving, serving_g=grams if sec != 'Sides' else '', kind=kind, used_in=used,
                 note='; '.join(note), **{k: nut[k] for k in NUT})
        key = tuple(r.values())
        if key in seen: continue
        seen.add(key); rows.append(r)
    head = ['section', 'name', 'serving', 'serving_g', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])

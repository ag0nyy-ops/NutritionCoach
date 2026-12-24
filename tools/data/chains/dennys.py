"""Denny's US: raw/dennys.txt -> csv/dennys.csv. raw is the official Core Menu Nutrition Guide PDF (October 2026,
linked from dennys.com/nutrition) read row by row from its text layer: 'SECTION|subheading|name|serving|cal|fat|
cal from fat|trans|sat|chol|sodium|carbs|fiber|protein|sugar' (the PDF's own column order). On the kids page the serving
sits in the name cell and is split off here. Rows printing two sizes as 'a/b' become two rows. Ranges like '0-120'
(kids soft drinks) are left empty."""
import csv, re, sys
SRC = ['cal', 'fat_g', 'cal_from_fat', 'trans_fat_g', 'sat_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'protein_g', 'sugar_g']
NUT = ['cal', 'cal_from_fat', 'fat_g', 'sat_fat_g', 'trans_fat_g', 'chol_mg', 'sodium_mg', 'carb_g', 'fiber_g', 'sugar_g', 'protein_g']
SPLIT_NAMES = {
    'English Muffin without margarine / English Muffin with margarine': ['English Muffin without margarine', 'English Muffin with margarine'],
    'Toast, White, without margarine / with margarine': ['Toast, White, without margarine', 'Toast, White, with margarine'],
    'New York Style Cheesecake Plain / with Strawberry Topping & Whipped Cream 5 oz / 7 oz': ['New York Style Cheesecake, Plain', 'New York Style Cheesecake with Strawberry Topping & Whipped Cream'],
    'Chicken Noodle Soup - bowl / cup': ['Chicken Noodle Soup, bowl', 'Chicken Noodle Soup, cup'],
    'Loaded Baked Potato Soup - bowl / cup': ['Loaded Baked Potato Soup, bowl', 'Loaded Baked Potato Soup, cup'],
    'Iced Tea (Unsweet/Sweet)': ['Iced Tea, Unsweet', 'Iced Tea, Sweet'],
}
SPLIT_SERV = {'New York Style Cheesecake Plain / with Strawberry Topping & Whipped Cream 5 oz / 7 oz': ['5 oz', '7 oz']}
COMP_SEC = {'CONDIMENTS': 'dressing, sauce or topping', 'BUILD YOUR OWN GRAND SLAM': 'Build Your Own Grand Slam: pick 4',
            'BUILD YOUR OWN OMELETTE': 'Build Your Own Omelette: plain omelette plus fillings', 'À LA CARTE SIDES': 'side choice or a la carte side',
            'SALAD ADD-ONS': 'protein to add to a salad', 'PREMIUM SIDES': 'premium side choice', 'KIDS’ SIDES': 'side for a kids meal'}
COMP_SUB = {'Build Your Own Jr. Grand Slam': 'Build Your Own Jr. Grand Slam: pick your items', 'Everyday Value Slam (all choices)': 'Everyday Value Slam: pick your items',
            'Wing Sauces:': 'sauce for wings', 'Diner Dipper:': 'Diner Dipper: pick your dippers'}
def title(s):
    return ' '.join(w.capitalize() if w.isupper() and len(w) > 1 else w for w in s.split()).replace('Entrées', 'Entrées')
def main(src, out):
    rows, seen, fix_next = [], set(), False
    for line in open(src, encoding='utf-8').read().rstrip('\n').split('\n'):
        c = line.split('|')
        sec, sub, name = c[0], c[1], c[2]
        if len(c) == 14 and name in SPLIT_SERV:
            serving, v = '/', c[3:]
        elif len(c) == 14:  # serving glued to the name
            m = re.match(r'^(.*?)\s+(\d+(?:\.\d+)?(?: (?:oz|ea|serv))?)$', name); assert m, line
            name, serving, v = m.group(1), m.group(2), c[3:]
        else:
            assert len(c) == 15, line
            serving, v = c[3], c[4:]
        if sub == 'Bacon with hash browns': sub = ''  # wrap of the row above, fixed below
        if name.endswith('Applewood-Smoked'): name += ' Bacon with hash browns'
        serving = serving.replace('55..55 oozz', '5.5 oz')
        v = ['' if re.match(r'^\d+-\d+$', x) else x for x in v]
        n = 2 if any('/' in x for x in v + [serving]) else 1
        names = SPLIT_NAMES.get(name, [name] * n) if n == 2 else [name]
        if n == 2:
            if name in SPLIT_SERV: servs = SPLIT_SERV[name]
            else:
                m = re.match(r'^([\d.]+)\s*/\s*([\d.]+)\s*(.*)$', serving)
                servs = [f'{m.group(1)} {m.group(3)}'.strip(), f'{m.group(2)} {m.group(3)}'.strip()] if m else [serving, serving]
        else: servs = [serving]
        for k in range(n):
            vals = [x.split('/')[k].strip() if '/' in x else x for x in v]
            d = dict(zip(SRC, vals))
            nm = names[k]
            kind, used = 'item', ''
            if sub in COMP_SUB: kind, used = 'component', COMP_SUB[sub]
            elif sec in COMP_SEC: kind, used = 'component', COMP_SEC[sec]
            elif nm.startswith('Add a'): kind, used = 'component', 'add-on'
            if sub == 'Diner Dipper:': nm = f'{nm} (Diner Dipper)'
            if sub.startswith('Everyday Value Slam'): nm = f'{nm} (Everyday Value Slam)'
            s = title(sec)
            if sub and kind == 'item': s += ': ' + sub.rstrip(':')
            sv = servs[k]
            if re.fullmatch(r'\d+', sv): sv = f'{sv} pieces' if sv != '1' else '1 piece'
            key = (nm, sv, tuple(vals))
            if key in seen: continue
            seen.add(key)
            rows.append(dict(section=s, name=nm, serving=sv, kind=kind, used_in=used, note='', **{k2: d[k2] for k2 in NUT}))
    head = ['section', 'name', 'serving', 'kind', 'used_in', 'note'] + NUT
    with open(out, 'w', newline='') as f:
        w = csv.DictWriter(f, head); w.writeheader(); w.writerows(rows)
    print(len(rows), 'rows', sum(r['kind'] == 'item' for r in rows), 'items')
if __name__ == '__main__': main(*sys.argv[1:])
